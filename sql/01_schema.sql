-- =====================================================================
-- 01_schema.sql
-- Exam Analytics Database: tables, keys and constraints
-- Normalized to 3NF: every fact is stored once and linked by keys.
-- =====================================================================

DROP TABLE IF EXISTS attempt_answers, attempts, questions, exams,
                     enrollments, courses, students CASCADE;

-- One row per student
CREATE TABLE students (
    student_id   SERIAL       PRIMARY KEY,
    full_name    VARCHAR(100) NOT NULL,
    email        VARCHAR(150) NOT NULL UNIQUE,
    city         VARCHAR(50)  NOT NULL,
    joined_on    DATE         NOT NULL
);

-- One row per course
CREATE TABLE courses (
    course_id    SERIAL       PRIMARY KEY,
    course_code  VARCHAR(10)  NOT NULL UNIQUE,
    title        VARCHAR(100) NOT NULL,
    department   VARCHAR(50)  NOT NULL
);

-- Which student takes which course (many-to-many bridge table)
CREATE TABLE enrollments (
    student_id   INT  NOT NULL REFERENCES students(student_id) ON DELETE CASCADE,
    course_id    INT  NOT NULL REFERENCES courses(course_id)   ON DELETE CASCADE,
    enrolled_on  DATE NOT NULL,
    PRIMARY KEY (student_id, course_id)
);

-- Each course has several exams during the term
CREATE TABLE exams (
    exam_id       SERIAL       PRIMARY KEY,
    course_id     INT          NOT NULL REFERENCES courses(course_id) ON DELETE CASCADE,
    title         VARCHAR(100) NOT NULL,
    exam_date     DATE         NOT NULL,
    duration_min  INT          NOT NULL CHECK (duration_min > 0),
    pass_mark_pct NUMERIC(5,2) NOT NULL CHECK (pass_mark_pct BETWEEN 0 AND 100)
);

-- Multiple-choice questions (options A to D) for each exam
CREATE TABLE questions (
    question_id    SERIAL      PRIMARY KEY,
    exam_id        INT         NOT NULL REFERENCES exams(exam_id) ON DELETE CASCADE,
    question_no    INT         NOT NULL CHECK (question_no > 0),
    question_text  TEXT        NOT NULL,
    difficulty     VARCHAR(10) NOT NULL CHECK (difficulty IN ('easy', 'medium', 'hard')),
    marks          INT         NOT NULL CHECK (marks > 0),
    correct_option CHAR(1)     NOT NULL CHECK (correct_option IN ('A', 'B', 'C', 'D')),
    UNIQUE (exam_id, question_no)
);

-- One attempt per student per exam
CREATE TABLE attempts (
    attempt_id    SERIAL       PRIMARY KEY,
    exam_id       INT          NOT NULL REFERENCES exams(exam_id)       ON DELETE CASCADE,
    student_id    INT          NOT NULL REFERENCES students(student_id) ON DELETE CASCADE,
    started_at    TIMESTAMP    NOT NULL,
    submitted_at  TIMESTAMP,
    status        VARCHAR(15)  NOT NULL DEFAULT 'in_progress'
                  CHECK (status IN ('in_progress', 'submitted')),
    score         INT          CHECK (score >= 0),
    UNIQUE (exam_id, student_id),
    CHECK (submitted_at IS NULL OR submitted_at >= started_at),
    CHECK (status = 'in_progress' OR (submitted_at IS NOT NULL AND score IS NOT NULL))
);

-- The option a student picked for each question (NULL = skipped)
CREATE TABLE attempt_answers (
    attempt_id      INT     NOT NULL REFERENCES attempts(attempt_id)   ON DELETE CASCADE,
    question_id     INT     NOT NULL REFERENCES questions(question_id) ON DELETE CASCADE,
    selected_option CHAR(1) CHECK (selected_option IN ('A', 'B', 'C', 'D')),
    is_correct      BOOLEAN NOT NULL,
    PRIMARY KEY (attempt_id, question_id)
);
