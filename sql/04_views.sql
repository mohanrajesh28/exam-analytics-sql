-- =====================================================================
-- 04_views.sql
-- Reusable views so reports don't repeat the same joins.
-- =====================================================================

-- Total marks available in each exam
CREATE OR REPLACE VIEW v_exam_totals AS
SELECT e.exam_id,
       e.course_id,
       e.title,
       e.exam_date,
       e.pass_mark_pct,
       SUM(q.marks) AS total_marks,
       COUNT(*)     AS question_count
FROM exams e
JOIN questions q ON q.exam_id = e.exam_id
GROUP BY e.exam_id;


-- One row per submitted attempt, with names, percentage and pass/fail
CREATE OR REPLACE VIEW v_attempt_results AS
SELECT a.attempt_id,
       s.student_id,
       s.full_name,
       c.course_id,
       c.course_code,
       c.title                                         AS course_title,
       c.department,
       t.exam_id,
       t.title                                         AS exam_title,
       t.exam_date,
       a.score,
       t.total_marks,
       ROUND(a.score * 100.0 / t.total_marks, 2)       AS percentage,
       (a.score * 100.0 / t.total_marks >= t.pass_mark_pct) AS passed,
       a.submitted_at - a.started_at                   AS time_taken
FROM attempts a
JOIN students s      ON s.student_id = a.student_id
JOIN v_exam_totals t ON t.exam_id    = a.exam_id
JOIN courses c       ON c.course_id  = t.course_id
WHERE a.status = 'submitted';


-- How each question performed
CREATE OR REPLACE VIEW v_question_stats AS
SELECT q.question_id,
       q.exam_id,
       e.title                                                  AS exam_title,
       q.question_no,
       q.difficulty,
       COUNT(aa.attempt_id)                                     AS times_answered,
       COUNT(aa.attempt_id) FILTER (WHERE aa.is_correct)        AS times_correct,
       COUNT(aa.attempt_id) FILTER (WHERE aa.selected_option IS NULL) AS times_skipped,
       ROUND(100.0 * COUNT(aa.attempt_id) FILTER (WHERE aa.is_correct)
             / NULLIF(COUNT(aa.attempt_id), 0), 2)              AS correct_rate_pct
FROM questions q
JOIN exams e                ON e.exam_id = q.exam_id
LEFT JOIN attempt_answers aa ON aa.question_id = q.question_id
GROUP BY q.question_id, e.title;
