-- =====================================================================
-- 07_performance.sql
-- Shows an index changing the query plan, using EXPLAIN ANALYZE.
-- Run this file on its own after setup and compare the two plans.
-- =====================================================================

-- The query: how did everyone answer one question?
-- attempt_answers is the biggest table (~33,000 rows).

-- ---------- 1. Without the index ----------
DROP INDEX IF EXISTS idx_answers_question;
ANALYZE attempt_answers;

EXPLAIN ANALYZE
SELECT selected_option, COUNT(*)
FROM attempt_answers
WHERE question_id = 42
GROUP BY selected_option;
-- Expect: "Seq Scan on attempt_answers" — every row is read.

-- ---------- 2. With the index ----------
CREATE INDEX idx_answers_question ON attempt_answers (question_id);
ANALYZE attempt_answers;

EXPLAIN ANALYZE
SELECT selected_option, COUNT(*)
FROM attempt_answers
WHERE question_id = 42
GROUP BY selected_option;
-- Expect: "Bitmap Index Scan on idx_answers_question" — only the
-- ~180 matching rows are read, and the execution time drops.
