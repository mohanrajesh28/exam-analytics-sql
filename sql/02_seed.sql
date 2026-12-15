-- =====================================================================
-- 02_seed.sql
-- Generates realistic sample data with generate_series() and random().
-- setseed() makes the "random" data identical on every run.
--   400 students, 6 courses, 18 exams, 180 questions,
--   ~3,300 attempts and ~33,000 answers.
-- =====================================================================

SELECT setseed(0.42) \gset

-- ---------- Courses ----------
INSERT INTO courses (course_code, title, department) VALUES
('CS101', 'Programming Fundamentals', 'Computer Science'),
('CS201', 'Database Systems',         'Computer Science'),
('CS301', 'Web Development',          'Computer Science'),
('MA101', 'Discrete Mathematics',     'Mathematics'),
('MA201', 'Probability & Statistics', 'Mathematics'),
('EC101', 'Digital Electronics',      'Electronics');

-- ---------- Students ----------
INSERT INTO students (full_name, email, city, joined_on)
SELECT fn || ' ' || ln,
       lower(fn || '.' || ln || g) || '@example.com',
       (ARRAY['Hyderabad','Bengaluru','Chennai','Mumbai','Pune','Vijayawada','Visakhapatnam','Delhi'])[1 + floor(random() * 8)::int],
       DATE '2025-06-01' + floor(random() * 60)::int
FROM (
    SELECT g,
           (ARRAY['Aarav','Ananya','Arjun','Diya','Ishaan','Kavya','Karthik','Lakshmi','Mohan','Meera',
                  'Nikhil','Pooja','Rahul','Riya','Sai','Sneha','Tarun','Varsha','Vikram','Yamini'])[1 + floor(random() * 20)::int] AS fn,
           (ARRAY['Reddy','Sharma','Rao','Iyer','Nair','Kumar','Patel','Verma','Naidu','Gupta',
                  'Menon','Joshi'])[1 + floor(random() * 12)::int] AS ln
    FROM generate_series(1, 400) AS g
) AS names;

-- ---------- Enrollments: each student takes 3 random courses ----------
INSERT INTO enrollments (student_id, course_id, enrolled_on)
SELECT s.student_id, c.course_id, DATE '2025-12-20' + floor(random() * 10)::int
FROM students s
CROSS JOIN LATERAL (
    SELECT course_id
    FROM courses
    WHERE s.student_id IS NOT NULL      -- ties the subquery to each student, so each gets its own random pick
    ORDER BY random()
    LIMIT 3
) c;

-- ---------- Exams: 3 per course (January, March, May 2026) ----------
INSERT INTO exams (course_id, title, exam_date, duration_min, pass_mark_pct)
SELECT c.course_id,
       c.course_code || ' - Exam ' || n,
       (DATE '2026-01-15' + c.course_id + ((n - 1) * 2 || ' months')::interval)::date,
       60,
       40
FROM courses c
CROSS JOIN generate_series(1, 3) AS n;

-- ---------- Questions: 10 per exam (4 easy, 3 medium, 3 hard) ----------
INSERT INTO questions (exam_id, question_no, question_text, difficulty, marks, correct_option)
SELECT e.exam_id,
       q,
       'Question ' || q || ' of ' || e.title,
       CASE WHEN q <= 4 THEN 'easy' WHEN q <= 7 THEN 'medium' ELSE 'hard' END,
       CASE WHEN q <= 4 THEN 1      WHEN q <= 7 THEN 2        ELSE 3      END,
       chr(65 + floor(random() * 4)::int)
FROM exams e
CROSS JOIN generate_series(1, 10) AS q;

-- ---------- Student ability (temporary, used only to generate answers) ----------
-- base  = how likely the student is to answer correctly
-- trend = how much they improve (or slip) from one exam to the next
CREATE TEMP TABLE student_skill AS
SELECT student_id,
       0.45 + random() * 0.45          AS base,
       (random() - 0.45) * 0.20        AS trend
FROM students;

-- ---------- Attempts: about 92% of enrolled students sit each exam ----------
INSERT INTO attempts (exam_id, student_id, started_at, submitted_at, status, score)
SELECT x.exam_id, x.student_id, x.started_at,
       x.started_at + ((20 + floor(random() * 40)::int) || ' minutes')::interval,
       'submitted',
       0                                   -- real score is calculated below
FROM (
    SELECT e.exam_id, en.student_id,
           e.exam_date + TIME '10:00' + (floor(random() * 15)::int || ' minutes')::interval AS started_at
    FROM enrollments en
    JOIN exams e ON e.course_id = en.course_id
    WHERE random() < 0.92
) x;

-- ---------- Answers ----------
WITH exam_seq AS (
    SELECT exam_id,
           ROW_NUMBER() OVER (PARTITION BY course_id ORDER BY exam_date) AS seq
    FROM exams
),
draws AS (
    SELECT a.attempt_id, q.question_id, q.correct_option,
           -- chance of a correct answer: ability + improvement - difficulty
           sk.base + sk.trend * (es.seq - 1)
             - CASE q.difficulty WHEN 'easy' THEN 0 WHEN 'medium' THEN 0.12 ELSE 0.25 END AS p_correct,
           random() AS r_answer,
           random() AS r_skip,
           floor(random() * 3)::int AS wrong_shift
    FROM attempts a
    JOIN exam_seq es      ON es.exam_id = a.exam_id
    JOIN questions q      ON q.exam_id = a.exam_id
    JOIN student_skill sk ON sk.student_id = a.student_id
)
INSERT INTO attempt_answers (attempt_id, question_id, selected_option, is_correct)
SELECT attempt_id, question_id,
       CASE
           WHEN r_skip < 0.03       THEN NULL                       -- skipped
           WHEN r_answer < p_correct THEN correct_option            -- right answer
           ELSE chr(65 + ((ascii(correct_option) - 65 + 1 + wrong_shift) % 4))  -- a wrong option
       END,
       (r_skip >= 0.03 AND r_answer < p_correct)
FROM draws;

-- ---------- Final scores = sum of marks for correct answers ----------
UPDATE attempts a
SET score = s.total
FROM (
    SELECT aa.attempt_id, COALESCE(SUM(q.marks) FILTER (WHERE aa.is_correct), 0) AS total
    FROM attempt_answers aa
    JOIN questions q ON q.question_id = aa.question_id
    GROUP BY aa.attempt_id
) s
WHERE s.attempt_id = a.attempt_id;

DROP TABLE student_skill;

-- Refresh the planner's statistics after the bulk load
ANALYZE;
