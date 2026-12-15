-- =====================================================================
-- 06_reports.sql
-- 15 analytical reports. Each one can be run on its own.
-- Concepts used: JOINs, GROUP BY/HAVING, subqueries, CTEs, CASE,
-- window functions (RANK, DENSE_RANK, ROW_NUMBER, LAG, NTILE,
-- running totals), FILTER and ROLLUP.
-- =====================================================================


-- ---------------------------------------------------------------------
-- R1. Pass rate and average percentage per course
-- ---------------------------------------------------------------------
SELECT course_code,
       course_title,
       COUNT(*)                                              AS attempts,
       ROUND(AVG(percentage), 2)                             AS avg_pct,
       ROUND(100.0 * COUNT(*) FILTER (WHERE passed) / COUNT(*), 2) AS pass_rate_pct
FROM v_attempt_results
GROUP BY course_code, course_title
ORDER BY pass_rate_pct DESC;


-- ---------------------------------------------------------------------
-- R2. Top 3 students in each course (by average percentage)
--     DENSE_RANK keeps ties on the same rank.
-- ---------------------------------------------------------------------
WITH student_avg AS (
    SELECT course_code, student_id, full_name,
           ROUND(AVG(percentage), 2) AS avg_pct
    FROM v_attempt_results
    GROUP BY course_code, student_id, full_name
),
ranked AS (
    SELECT *,
           DENSE_RANK() OVER (PARTITION BY course_code ORDER BY avg_pct DESC) AS course_rank
    FROM student_avg
)
SELECT course_code, course_rank, full_name, avg_pct
FROM ranked
WHERE course_rank <= 3
ORDER BY course_code, course_rank, full_name;


-- ---------------------------------------------------------------------
-- R3. Pass-rate trend: how each exam compares with the previous one
--     in the same course (LAG).
-- ---------------------------------------------------------------------
WITH exam_pass AS (
    SELECT course_code, exam_title, exam_date,
           ROUND(100.0 * COUNT(*) FILTER (WHERE passed) / COUNT(*), 2) AS pass_rate_pct
    FROM v_attempt_results
    GROUP BY course_code, exam_title, exam_date
)
SELECT course_code,
       exam_title,
       pass_rate_pct,
       LAG(pass_rate_pct) OVER (PARTITION BY course_code ORDER BY exam_date)                 AS previous_pct,
       pass_rate_pct - LAG(pass_rate_pct) OVER (PARTITION BY course_code ORDER BY exam_date) AS change_pct
FROM exam_pass
ORDER BY course_code, exam_date;


-- ---------------------------------------------------------------------
-- R4. The 10 hardest questions (lowest correct rate)
-- ---------------------------------------------------------------------
SELECT exam_title, question_no, difficulty, times_answered, correct_rate_pct
FROM v_question_stats
WHERE times_answered >= 50
ORDER BY correct_rate_pct, exam_title, question_no
LIMIT 10;


-- ---------------------------------------------------------------------
-- R5. Students who improved by 15+ points from their first exam
--     to their latest exam in a course.
-- ---------------------------------------------------------------------
WITH ordered AS (
    SELECT student_id, full_name, course_code, exam_date, percentage,
           ROW_NUMBER() OVER (PARTITION BY student_id, course_code ORDER BY exam_date)      AS first_n,
           ROW_NUMBER() OVER (PARTITION BY student_id, course_code ORDER BY exam_date DESC) AS last_n
    FROM v_attempt_results
),
first_last AS (
    SELECT student_id, full_name, course_code,
           MAX(percentage) FILTER (WHERE first_n = 1) AS first_pct,
           MAX(percentage) FILTER (WHERE last_n  = 1) AS latest_pct,
           COUNT(*)                                   AS exams_taken
    FROM ordered
    GROUP BY student_id, full_name, course_code
)
SELECT full_name, course_code, first_pct, latest_pct,
       latest_pct - first_pct AS improvement
FROM first_last
WHERE exams_taken >= 2
  AND latest_pct - first_pct >= 15
ORDER BY improvement DESC;


-- ---------------------------------------------------------------------
-- R6. Students slipping: dropped 15+ points since their previous exam
-- ---------------------------------------------------------------------
WITH with_prev AS (
    SELECT full_name, course_code, exam_title, percentage,
           LAG(percentage) OVER (PARTITION BY student_id, course_code ORDER BY exam_date) AS prev_pct
    FROM v_attempt_results
)
SELECT full_name, course_code, exam_title, prev_pct, percentage,
       percentage - prev_pct AS change
FROM with_prev
WHERE percentage - prev_pct <= -15
ORDER BY change;


-- ---------------------------------------------------------------------
-- R7. Enrolled students who missed an exam (anti-join)
-- ---------------------------------------------------------------------
SELECT s.full_name, c.course_code, e.title AS missed_exam, e.exam_date
FROM enrollments en
JOIN students s ON s.student_id = en.student_id
JOIN courses c  ON c.course_id  = en.course_id
JOIN exams e    ON e.course_id  = en.course_id
LEFT JOIN attempts a
       ON a.exam_id = e.exam_id AND a.student_id = en.student_id
WHERE a.attempt_id IS NULL
ORDER BY e.exam_date, c.course_code, s.full_name;


-- ---------------------------------------------------------------------
-- R8. Correct-answer rate by difficulty in each course
-- ---------------------------------------------------------------------
SELECT c.course_code,
       ROUND(100.0 * COUNT(*) FILTER (WHERE aa.is_correct AND q.difficulty = 'easy')
             / NULLIF(COUNT(*) FILTER (WHERE q.difficulty = 'easy'), 0), 2)   AS easy_pct,
       ROUND(100.0 * COUNT(*) FILTER (WHERE aa.is_correct AND q.difficulty = 'medium')
             / NULLIF(COUNT(*) FILTER (WHERE q.difficulty = 'medium'), 0), 2) AS medium_pct,
       ROUND(100.0 * COUNT(*) FILTER (WHERE aa.is_correct AND q.difficulty = 'hard')
             / NULLIF(COUNT(*) FILTER (WHERE q.difficulty = 'hard'), 0), 2)   AS hard_pct
FROM attempt_answers aa
JOIN questions q ON q.question_id = aa.question_id
JOIN exams e     ON e.exam_id     = q.exam_id
JOIN courses c   ON c.course_id   = e.course_id
GROUP BY c.course_code
ORDER BY c.course_code;


-- ---------------------------------------------------------------------
-- R9. Grade distribution (CASE buckets)
-- ---------------------------------------------------------------------
SELECT CASE
           WHEN percentage >= 85 THEN 'A (85-100)'
           WHEN percentage >= 70 THEN 'B (70-84)'
           WHEN percentage >= 55 THEN 'C (55-69)'
           WHEN percentage >= 40 THEN 'D (40-54)'
           ELSE                       'F (below 40)'
       END                                              AS grade,
       COUNT(*)                                         AS attempts,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS share_pct
FROM v_attempt_results
GROUP BY grade
ORDER BY grade;


-- ---------------------------------------------------------------------
-- R10. Running total of submissions by exam day
-- ---------------------------------------------------------------------
SELECT exam_date,
       COUNT(*)                                  AS submissions,
       SUM(COUNT(*)) OVER (ORDER BY exam_date)   AS running_total
FROM v_attempt_results
GROUP BY exam_date
ORDER BY exam_date;


-- ---------------------------------------------------------------------
-- R11. Each student's quartile within every exam (NTILE)
--      Shows only the top quartile of the first exam as a sample.
-- ---------------------------------------------------------------------
WITH quartiles AS (
    SELECT exam_id, exam_title, full_name, percentage,
           NTILE(4) OVER (PARTITION BY exam_id ORDER BY percentage DESC) AS quartile
    FROM v_attempt_results
)
SELECT exam_title, full_name, percentage, quartile
FROM quartiles
WHERE exam_id = (SELECT MIN(exam_id) FROM exams)
  AND quartile = 1
ORDER BY percentage DESC;


-- ---------------------------------------------------------------------
-- R12. Average time taken per exam, and the fastest student who passed
-- ---------------------------------------------------------------------
WITH fastest AS (
    SELECT exam_id, full_name, time_taken,
           ROW_NUMBER() OVER (PARTITION BY exam_id ORDER BY time_taken, full_name) AS rn
    FROM v_attempt_results
    WHERE passed
)
SELECT r.exam_title,
       ROUND(AVG(EXTRACT(EPOCH FROM r.time_taken) / 60), 1) AS avg_minutes,
       f.full_name                                         AS fastest_pass,
       EXTRACT(EPOCH FROM f.time_taken) / 60               AS fastest_minutes
FROM v_attempt_results r
JOIN fastest f ON f.exam_id = r.exam_id AND f.rn = 1
GROUP BY r.exam_id, r.exam_title, f.full_name, f.time_taken
ORDER BY r.exam_id;


-- ---------------------------------------------------------------------
-- R13. Department and course summary with subtotals (ROLLUP)
-- ---------------------------------------------------------------------
SELECT CASE WHEN GROUPING(department) = 1 THEN 'All departments' ELSE department END AS department,
       CASE WHEN GROUPING(department)  = 1 THEN 'Grand total'
            WHEN GROUPING(course_code) = 1 THEN 'Subtotal'
            ELSE course_code END                                                AS course_code,
       COUNT(*)                                                                 AS attempts,
       ROUND(AVG(percentage), 2)                                                AS avg_pct
FROM v_attempt_results
GROUP BY ROLLUP (v_attempt_results.department, v_attempt_results.course_code)
ORDER BY GROUPING(v_attempt_results.department), v_attempt_results.department,
         GROUPING(v_attempt_results.course_code), v_attempt_results.course_code;


-- ---------------------------------------------------------------------
-- R14. Questions skipped most often
-- ---------------------------------------------------------------------
SELECT exam_title, question_no, difficulty, times_skipped,
       ROUND(100.0 * times_skipped / NULLIF(times_answered, 0), 2) AS skip_rate_pct
FROM v_question_stats
ORDER BY times_skipped DESC, exam_title, question_no
LIMIT 10;


-- ---------------------------------------------------------------------
-- R15. Students who beat the course average in every exam they took
--      (correlated subquery inside a CTE)
-- ---------------------------------------------------------------------
WITH vs_avg AS (
    SELECT r.student_id, r.full_name, r.course_code, r.percentage,
           (SELECT AVG(r2.percentage)
            FROM v_attempt_results r2
            WHERE r2.exam_id = r.exam_id) AS exam_avg
    FROM v_attempt_results r
)
SELECT full_name, course_code,
       COUNT(*)                   AS exams_taken,
       ROUND(AVG(percentage), 2)  AS avg_pct
FROM vs_avg
GROUP BY student_id, full_name, course_code
HAVING COUNT(*) = 3
   AND BOOL_AND(percentage > exam_avg)
ORDER BY avg_pct DESC;
