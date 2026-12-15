-- =====================================================================
-- 03_indexes.sql
-- Indexes on the foreign-key columns used in joins and filters.
-- (Primary keys and UNIQUE constraints already create their own indexes.)
-- =====================================================================

-- "All exams of a course"
CREATE INDEX IF NOT EXISTS idx_exams_course        ON exams (course_id);

-- "All questions of an exam" is already covered by UNIQUE (exam_id, question_no)

-- "All attempts by a student" (UNIQUE (exam_id, student_id) only helps when exam_id is given)
CREATE INDEX IF NOT EXISTS idx_attempts_student    ON attempts (student_id);

-- "How did everyone answer this question?" (the biggest table, ~33,000 rows)
CREATE INDEX IF NOT EXISTS idx_answers_question    ON attempt_answers (question_id);

-- "Which students are in this course?"
CREATE INDEX IF NOT EXISTS idx_enrollments_course  ON enrollments (course_id);
