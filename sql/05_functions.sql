-- =====================================================================
-- 05_functions.sql
-- A reporting function and a transactional procedure.
-- =====================================================================

-- ---------------------------------------------------------------------
-- fn_student_report(student_id)
-- Every exam the student took, with their percentage and class rank.
-- Usage: SELECT * FROM fn_student_report(7);
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_student_report(p_student_id INT)
RETURNS TABLE (
    course_code  VARCHAR,
    exam_title   VARCHAR,
    exam_date    DATE,
    percentage   NUMERIC,
    passed       BOOLEAN,
    class_rank   BIGINT,
    class_size   BIGINT
)
LANGUAGE sql
STABLE
AS $$
    WITH ranked AS (
        SELECT r.*,
               RANK()   OVER (PARTITION BY r.exam_id ORDER BY r.percentage DESC) AS class_rank,
               COUNT(*) OVER (PARTITION BY r.exam_id)                            AS class_size
        FROM v_attempt_results r
    )
    SELECT course_code, exam_title, exam_date, percentage, passed, class_rank, class_size
    FROM ranked
    WHERE student_id = p_student_id
    ORDER BY exam_date;
$$;


-- ---------------------------------------------------------------------
-- sp_submit_attempt(exam_id, student_id, answers)
-- Saves a whole exam submission as ONE transaction:
--   1. checks the student is enrolled and hasn't attempted already
--   2. inserts the attempt
--   3. inserts every answer and marks it right or wrong
--   4. calculates the score and marks the attempt as submitted
-- If any step fails, PostgreSQL rolls back everything, so there is
-- never a half-saved attempt.
--
-- answers is JSON like: {"1": "A", "2": "C", "3": null, ...}
--   key = question_no, value = chosen option (null = skipped)
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_submit_attempt(
    p_exam_id    INT,
    p_student_id INT,
    p_answers    JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_attempt_id INT;
    v_score      INT;
BEGIN
    -- 1. Validation
    IF NOT EXISTS (
        SELECT 1
        FROM exams e
        JOIN enrollments en ON en.course_id = e.course_id
        WHERE e.exam_id = p_exam_id AND en.student_id = p_student_id
    ) THEN
        RAISE EXCEPTION 'Student % is not enrolled in the course for exam %', p_student_id, p_exam_id;
    END IF;

    IF EXISTS (SELECT 1 FROM attempts WHERE exam_id = p_exam_id AND student_id = p_student_id) THEN
        RAISE EXCEPTION 'Student % has already attempted exam %', p_student_id, p_exam_id;
    END IF;

    -- 2. Create the attempt
    INSERT INTO attempts (exam_id, student_id, started_at, status)
    VALUES (p_exam_id, p_student_id, now() - interval '45 minutes', 'in_progress')
    RETURNING attempt_id INTO v_attempt_id;

    -- 3. Save every answer (questions missing from the JSON count as skipped)
    INSERT INTO attempt_answers (attempt_id, question_id, selected_option, is_correct)
    SELECT v_attempt_id,
           q.question_id,
           p_answers ->> q.question_no::text,
           COALESCE(p_answers ->> q.question_no::text = q.correct_option, false)
    FROM questions q
    WHERE q.exam_id = p_exam_id;

    -- 4. Score and submit
    SELECT COALESCE(SUM(q.marks), 0)
    INTO v_score
    FROM attempt_answers aa
    JOIN questions q ON q.question_id = aa.question_id
    WHERE aa.attempt_id = v_attempt_id AND aa.is_correct;

    UPDATE attempts
    SET score = v_score, submitted_at = now(), status = 'submitted'
    WHERE attempt_id = v_attempt_id;

    RAISE NOTICE 'Attempt % saved with score %', v_attempt_id, v_score;
END;
$$;
