-- =====================================================================
-- setup.sql: builds the whole database in order.
-- Usage (from the project folder):
--   createdb exam_analytics
--   psql -d exam_analytics -f setup.sql
-- =====================================================================
\set ON_ERROR_STOP on

\echo '1/5 Creating tables...'
\ir sql/01_schema.sql
\echo '2/5 Loading sample data...'
\ir sql/02_seed.sql
\echo '3/5 Creating indexes...'
\ir sql/03_indexes.sql
\echo '4/5 Creating views...'
\ir sql/04_views.sql
\echo '5/5 Creating functions and procedures...'
\ir sql/05_functions.sql

\echo 'Done. Row counts:'
SELECT 'students' AS table_name, COUNT(*) AS rows FROM students
UNION ALL SELECT 'courses',         COUNT(*) FROM courses
UNION ALL SELECT 'enrollments',     COUNT(*) FROM enrollments
UNION ALL SELECT 'exams',           COUNT(*) FROM exams
UNION ALL SELECT 'questions',       COUNT(*) FROM questions
UNION ALL SELECT 'attempts',        COUNT(*) FROM attempts
UNION ALL SELECT 'attempt_answers', COUNT(*) FROM attempt_answers;
