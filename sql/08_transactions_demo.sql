-- =====================================================================
-- 08_transactions_demo.sql
-- Demonstrates sp_submit_attempt: a full submission saved in one
-- transaction, and a failing submission that leaves nothing behind.
-- =====================================================================

-- A new student enrolls in CS201 (Database Systems)
INSERT INTO students (full_name, email, city, joined_on)
VALUES ('Demo Student', 'demo.student@example.com', 'Hyderabad', CURRENT_DATE)
ON CONFLICT (email) DO NOTHING;

INSERT INTO enrollments (student_id, course_id, enrolled_on)
SELECT s.student_id, c.course_id, CURRENT_DATE
FROM students s, courses c
WHERE s.email = 'demo.student@example.com' AND c.course_code = 'CS201'
ON CONFLICT DO NOTHING;

-- 1. A valid submission: questions 1-6 answered correctly,
--    7-9 answered wrongly, question 10 skipped
DO $$
DECLARE
    v_student INT := (SELECT student_id FROM students WHERE email = 'demo.student@example.com');
    v_exam    INT := (SELECT e.exam_id FROM exams e JOIN courses c ON c.course_id = e.course_id
                      WHERE c.course_code = 'CS201' ORDER BY e.exam_date LIMIT 1);
    v_answers JSONB;
BEGIN
    SELECT jsonb_object_agg(
               question_no::text,
               CASE WHEN question_no <= 6 THEN correct_option           -- right
                    ELSE chr(65 + (ascii(correct_option) - 64) % 4)    -- wrong
               END)
    INTO v_answers
    FROM questions
    WHERE exam_id = v_exam AND question_no <= 9;

    IF NOT EXISTS (SELECT 1 FROM attempts WHERE student_id = v_student AND exam_id = v_exam) THEN
        CALL sp_submit_attempt(v_exam, v_student, v_answers);
    END IF;
END $$;

SELECT * FROM fn_student_report(
    (SELECT student_id FROM students WHERE email = 'demo.student@example.com'));

-- 2. Submitting the same exam again fails, and the whole call rolls back
DO $$
DECLARE
    v_student INT := (SELECT student_id FROM students WHERE email = 'demo.student@example.com');
    v_exam    INT := (SELECT e.exam_id FROM exams e JOIN courses c ON c.course_id = e.course_id
                      WHERE c.course_code = 'CS201' ORDER BY e.exam_date LIMIT 1);
BEGIN
    CALL sp_submit_attempt(v_exam, v_student, '{"1":"A"}');
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Rejected as expected: %', SQLERRM;
END $$;

-- Still exactly one attempt for the demo student on that exam
SELECT COUNT(*) AS demo_attempts
FROM attempts a
JOIN students s ON s.student_id = a.student_id
WHERE s.email = 'demo.student@example.com';
