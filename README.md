# Exam Analytics Database (PostgreSQL)

A PostgreSQL database for an online exam platform, built to answer the questions a college actually asks: *Who are the top students in each course? Which questions are too hard? Who is improving and who is slipping? Who missed an exam?*

It covers the full workflow of a SQL developer: a normalized schema with constraints, realistic generated data, reusable views, a reporting function, a transactional stored procedure, 15 analytical reports and an index tuned with `EXPLAIN ANALYZE`.

## Highlights

- **Schema design:** 7 tables in 3NF, with primary keys, foreign keys, `UNIQUE` and `CHECK` constraints that stop bad data at the database level
- **Realistic data:** 400 students, 6 courses, 18 exams, 180 questions, 3,320 attempts and 33,200 answers, generated with `generate_series()` and a fixed `setseed()` so every run gives the same results
- **Analytics:** 15 reports using multi-table joins, CTEs, subqueries, `CASE`, `FILTER`, `ROLLUP` and window functions (`RANK`, `DENSE_RANK`, `ROW_NUMBER`, `LAG`, `NTILE`, running totals)
- **Reusable logic:** 3 views, a `fn_student_report()` function and a `sp_submit_attempt()` procedure
- **Transactions:** a whole exam submission is saved atomically, so a failure never leaves a half-saved attempt
- **Performance:** indexes on foreign keys, with a before/after `EXPLAIN ANALYZE` demo (sequential scan → bitmap index scan, about 5× faster)

## Schema

```mermaid
erDiagram
    STUDENTS ||--o{ ENROLLMENTS : "enrolls in"
    COURSES  ||--o{ ENROLLMENTS : has
    COURSES  ||--o{ EXAMS : has
    EXAMS    ||--o{ QUESTIONS : contains
    EXAMS    ||--o{ ATTEMPTS : "is taken in"
    STUDENTS ||--o{ ATTEMPTS : makes
    ATTEMPTS ||--o{ ATTEMPT_ANSWERS : records
    QUESTIONS ||--o{ ATTEMPT_ANSWERS : "is answered in"

    STUDENTS {
        int student_id PK
        varchar full_name
        varchar email UK
        varchar city
        date joined_on
    }
    COURSES {
        int course_id PK
        varchar course_code UK
        varchar title
        varchar department
    }
    ENROLLMENTS {
        int student_id PK, FK
        int course_id PK, FK
        date enrolled_on
    }
    EXAMS {
        int exam_id PK
        int course_id FK
        varchar title
        date exam_date
        int duration_min
        numeric pass_mark_pct
    }
    QUESTIONS {
        int question_id PK
        int exam_id FK
        int question_no
        varchar difficulty
        int marks
        char correct_option
    }
    ATTEMPTS {
        int attempt_id PK
        int exam_id FK
        int student_id FK
        timestamp started_at
        timestamp submitted_at
        varchar status
        int score
    }
    ATTEMPT_ANSWERS {
        int attempt_id PK, FK
        int question_id PK, FK
        char selected_option
        boolean is_correct
    }
```

Key design decisions:

- `enrollments` is a **bridge table** for the many-to-many relationship between students and courses, with a composite primary key.
- `UNIQUE (exam_id, student_id)` on `attempts` enforces **one attempt per student per exam**.
- `CHECK` constraints keep values valid: difficulty is easy/medium/hard, options are A–D, a submitted attempt must have a score and a submit time, and the submit time can't be before the start time.
- Total marks are **not stored**. They're calculated from `questions` in the `v_exam_totals` view, so they can never go out of sync.

## Project structure

```
exam-analytics-sql/
├── setup.sql                    # builds everything in order (run this first)
└── sql/
    ├── 01_schema.sql            # tables, keys and constraints
    ├── 02_seed.sql              # generated sample data
    ├── 03_indexes.sql           # indexes on join/filter columns
    ├── 04_views.sql             # v_exam_totals, v_attempt_results, v_question_stats
    ├── 05_functions.sql         # fn_student_report(), sp_submit_attempt()
    ├── 06_reports.sql           # 15 analytical reports
    ├── 07_performance.sql       # EXPLAIN ANALYZE before/after an index
    └── 08_transactions_demo.sql # submitting an exam through the procedure
```

## How to run

Requires PostgreSQL 12 or later.

```bash
# macOS (Homebrew)
brew install postgresql@16
brew services start postgresql@16

# create the database and build everything
createdb exam_analytics
psql -d exam_analytics -f setup.sql

# run the reports and demos
psql -d exam_analytics -f sql/06_reports.sql
psql -d exam_analytics -f sql/07_performance.sql
psql -d exam_analytics -f sql/08_transactions_demo.sql
```

`setup.sql` drops and recreates the tables, so it's safe to run again at any time.

## Reports (`sql/06_reports.sql`)

| # | Question it answers | Main techniques |
|---|---|---|
| R1 | Pass rate and average score per course | `GROUP BY`, `FILTER` |
| R2 | Top 3 students in each course | CTE, `DENSE_RANK() OVER (PARTITION BY ...)` |
| R3 | Is each exam's pass rate better or worse than the last one? | `LAG()` |
| R4 | The 10 hardest questions | view, `ORDER BY ... LIMIT` |
| R5 | Students who improved 15+ points from first to latest exam | `ROW_NUMBER()`, conditional aggregation |
| R6 | Students who dropped 15+ points since their previous exam | `LAG()` per student and course |
| R7 | Enrolled students who missed an exam | anti-join (`LEFT JOIN ... IS NULL`) |
| R8 | Correct-answer rate by difficulty per course | 4-table join, `FILTER`, `NULLIF` |
| R9 | Grade distribution (A–F) | `CASE`, window over an aggregate |
| R10 | Running total of submissions by exam day | `SUM() OVER (ORDER BY ...)` |
| R11 | Students in the top quartile of an exam | `NTILE(4)` |
| R12 | Average time taken and the fastest student who passed | `ROW_NUMBER()`, `EXTRACT(EPOCH ...)` |
| R13 | Department and course summary with subtotals | `ROLLUP`, `GROUPING()` |
| R14 | Questions skipped most often | view, ratio with `NULLIF` |
| R15 | Students who beat the exam average in every exam | correlated subquery, `BOOL_AND`, `HAVING` |

Sample output (R13):

```
    department    | course_code | attempts | avg_pct
------------------+-------------+----------+---------
 Computer Science | CS101       |      577 |   50.15
 Computer Science | CS201       |      532 |   51.38
 Computer Science | CS301       |      514 |   50.50
 Computer Science | Subtotal    |     1623 |   50.67
 Electronics      | EC101       |      577 |   50.96
 Electronics      | Subtotal    |      577 |   50.96
 Mathematics      | MA101       |      560 |   51.58
 Mathematics      | MA201       |      560 |   50.68
 Mathematics      | Subtotal    |     1120 |   51.13
 All departments  | Grand total |     3320 |   50.87
```

## Function and procedure

```sql
-- Every exam a student took, with percentage and class rank
SELECT * FROM fn_student_report(7);

-- Submit an exam: {question_no: chosen option}, missing questions count as skipped
CALL sp_submit_attempt(2, 401, '{"1":"A","2":"C","3":"B"}');
```

`sp_submit_attempt` checks enrollment, blocks a second attempt, saves every answer, marks it right or wrong, calculates the score and submits the attempt. All of it runs in one transaction, so if any step fails, nothing is saved.

## Performance

`sql/07_performance.sql` runs the same query with and without `idx_answers_question` on the 33,200-row `attempt_answers` table:

| | Plan | Execution time |
|---|---|---|
| Without index | Seq Scan (reads every row) | ~1.3 ms |
| With index | Bitmap Index Scan (reads only the ~190 matching rows) | ~0.27 ms |

The gap grows with the table: a sequential scan gets slower as rows are added, while the index lookup stays fast.

## Skills demonstrated

PostgreSQL · data modeling and normalization · primary, foreign, unique and check constraints · joins (inner, left, anti-joins) · aggregation with `GROUP BY`, `HAVING`, `FILTER`, `ROLLUP` · subqueries and CTEs · window functions · views · SQL and PL/pgSQL functions and procedures · transactions and error handling · indexing and `EXPLAIN ANALYZE`
