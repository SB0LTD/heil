-- # Messages contract programs (B11 wave 6). Recorded by record_messages.py.

-- program unique
CREATE TABLE u (a int PRIMARY KEY, b text UNIQUE, c int);
INSERT INTO u VALUES (1, 'x', 1);
INSERT INTO u VALUES (1, 'y', 2);
INSERT INTO u VALUES (2, 'x', 2);
INSERT INTO u VALUES (2, 'y', 2);
UPDATE u SET b = 'x' WHERE a = 2;
UPDATE u SET a = 1 WHERE a = 2;
INSERT INTO u VALUES (3, 'z', 3), (3, 'w', 3);
CREATE TABLE u2 (a int, b int, CONSTRAINT u2_ab UNIQUE (a, b));
INSERT INTO u2 VALUES (1, 2);
INSERT INTO u2 VALUES (1, 2);
INSERT INTO u2 VALUES (1, NULL);
INSERT INTO u2 VALUES (1, NULL);
CREATE SCHEMA s;
CREATE TABLE s.t (id int PRIMARY KEY);
INSERT INTO s.t VALUES (1), (1);
CREATE TABLE ut (name text PRIMARY KEY, d date UNIQUE);
INSERT INTO ut VALUES ('it''s', '2024-01-02');
INSERT INTO ut VALUES ('it''s', '2024-01-03');
INSERT INTO ut VALUES ('b', '2024-01-02');
CREATE UNIQUE INDEX u_c ON u (c);
INSERT INTO u VALUES (9, 'q', 1);
CREATE TABLE "Mixed Case" ("Col" int PRIMARY KEY);
INSERT INTO "Mixed Case" VALUES (1), (1);

-- program not_null
CREATE TABLE nn (a int NOT NULL, b text, c int);
INSERT INTO nn VALUES (NULL, 'x', 1);
INSERT INTO nn (b) VALUES ('y');
INSERT INTO nn VALUES (1, 'x', 1);
UPDATE nn SET a = NULL;
CREATE TABLE nn2 (id int PRIMARY KEY, d date, n numeric(5,2), t text NOT NULL, f float8, bo boolean);
INSERT INTO nn2 VALUES (1, '2024-01-02', 3.5, NULL, 1.5, true);
INSERT INTO nn2 (t) VALUES ('x');
CREATE SCHEMA s;
CREATE TABLE s.nn (a int NOT NULL);
INSERT INTO s.nn VALUES (NULL);

-- program check
CREATE TABLE ck (a int CHECK (a > 0), b int, CONSTRAINT b_small CHECK (b < 10));
INSERT INTO ck VALUES (0, 1);
INSERT INTO ck VALUES (1, 10);
INSERT INTO ck VALUES (1, 1);
UPDATE ck SET a = -1;
CREATE TABLE ck2 (a int, b int, CHECK (a < b));
INSERT INTO ck2 VALUES (2, 1);
ALTER TABLE ck ADD CONSTRAINT big CHECK (a > 5);

-- program foreign_key
CREATE TABLE p (id int PRIMARY KEY);
CREATE TABLE c (id int PRIMARY KEY, pid int REFERENCES p);
INSERT INTO p VALUES (1);
INSERT INTO c VALUES (1, 2);
INSERT INTO c VALUES (1, 1);
UPDATE c SET pid = 3;
DELETE FROM p;
UPDATE p SET id = 5;
CREATE TABLE p2 (x int, y int, PRIMARY KEY (x, y));
CREATE TABLE c2 (a int, b int, CONSTRAINT c2_fk FOREIGN KEY (a, b) REFERENCES p2 (x, y));
INSERT INTO c2 VALUES (1, 2);
CREATE TABLE c3 (pid int REFERENCES p ON DELETE RESTRICT);
INSERT INTO c3 VALUES (1);
DELETE FROM c;
DELETE FROM p;
ALTER TABLE c ADD CONSTRAINT c_self FOREIGN KEY (id) REFERENCES p2 (x);

-- program exclusion
CREATE TABLE ex (a int, EXCLUDE USING btree (a WITH =));
INSERT INTO ex VALUES (1);
INSERT INTO ex VALUES (1);

-- program undefined
SELECT * FROM nope;
SELECT nope FROM (SELECT 1 AS a) s;
CREATE TABLE t (a int, abc int);
SELECT b FROM t;
SELECT t.b FROM t;
SELECT x.a FROM t;
SELECT ab FROM t;
SELECT t.ab FROM t;
SELECT nofunc(1);
SELECT lower(1, 2);
SELECT lower(1);
SELECT 1 +++ 2;
-- # ZPM does not keep an operator's position.
-- fields SVCMH
SELECT 'a'::text - 1;
SELECT * FROM s.nope;
SELECT * FROM pg_catalog.nope;
INSERT INTO t (b) VALUES (1);
UPDATE t SET b = 1;
SELECT a FROM t WHERE c = 1;
SELECT 1 FROM t
  WHERE zz = 1;
SELECT * FROM t JOIN t u ON t.a = u.b;
SELECT nosuch.x;
-- # Unknown type names keep the engine's fixed text (not converted).
-- fields SVC
SELECT 'x'::nosuchtype;
-- fields SVC
CREATE TABLE t2 (a nosuchtype);

-- program syntax
SELEC 1;
SELECT 1 +;
SELECT (1;
SELECT 'abc;
SELECT 1 FROM;
CREATE TABLE (a int);
SELECT 1,;
SELECT * FROM t WHERE;
-- # gram.y fails at the next token; ZPM's parser at VALUES.
-- fields SVC
INSERT INTO VALUES (1);
SELECT "unterminated;
SELECT 1; SELEC 2;
SELECT 'ü', bad bad;

-- program bad_input
SELECT 'x'::int;
SELECT ''::int;
SELECT '99999999999'::int;
SELECT 2147483647 + 1;
SELECT 1/0;
SELECT 1.0/0;
SELECT 5 % 0;
CREATE TABLE v (a varchar(3), b numeric(3,1), c int, d char(2), e smallint, f bigint);
INSERT INTO v VALUES ('abcd', 1, 1);
INSERT INTO v VALUES ('a', 100, 1);
INSERT INTO v VALUES ('a', 1, 'x');
INSERT INTO v (d) VALUES ('abc');
INSERT INTO v (e) VALUES (40000);
INSERT INTO v (f) VALUES ('1e30');
SELECT 'abc'::date;
SELECT '1.5'::int;
SELECT 'tru'::boolean;
SELECT 32768::smallint;
SELECT 'abc'::numeric;
-- fields SVCMP
SELECT '2024-13-01'::date;
SELECT 'x'::float8;
SELECT '9223372036854775808'::bigint;
SELECT 'abc'::uuid;
INSERT INTO v (c) SELECT 'x';
UPDATE v SET c = 'y';
SELECT sqrt(-1);
SELECT ln(0);

-- program privileges
CREATE ROLE w6m_r;
CREATE TABLE pt (a int);
CREATE SCHEMA ps;
CREATE SEQUENCE pseq;
CREATE FUNCTION pf() RETURNS int LANGUAGE sql AS 'SELECT 1';
REVOKE EXECUTE ON FUNCTION pf() FROM PUBLIC;
CREATE VIEW pv AS SELECT * FROM pt;
SET ROLE w6m_r;
SELECT * FROM pt;
INSERT INTO pt VALUES (1);
UPDATE pt SET a = 1;
DELETE FROM pt;
SELECT * FROM pv;
CREATE TABLE ps.x (a int);
SELECT * FROM ps.y;
SELECT nextval('pseq');
SELECT currval('pseq');
SELECT pf();
DROP TABLE pt;
CREATE SCHEMA w6m_s;
RESET ROLE;
GRANT SELECT (a) ON pt TO w6m_r;
SET ROLE w6m_r;
SELECT a FROM pt;
UPDATE pt SET a = 2;
RESET ROLE;

-- program exists
CREATE TABLE e (a int);
CREATE TABLE e (a int);
CREATE TABLE IF NOT EXISTS e (a int);
DROP TABLE nope;
DROP TABLE IF EXISTS nope;
CREATE SCHEMA es;
CREATE SCHEMA es;
CREATE SCHEMA IF NOT EXISTS es;
DROP SCHEMA nos;
DROP SCHEMA IF EXISTS nos;
CREATE INDEX ei ON e (a);
CREATE INDEX ei ON e (a);
CREATE INDEX IF NOT EXISTS ei ON e (a);
DROP INDEX nope_i;
DROP INDEX IF EXISTS nope_i;
CREATE SEQUENCE es1;
CREATE SEQUENCE es1;
CREATE SEQUENCE IF NOT EXISTS es1;
DROP SEQUENCE nope;
DROP SEQUENCE IF EXISTS nope;
CREATE VIEW ev AS SELECT 1 AS x;
CREATE VIEW ev AS SELECT 1 AS x;
DROP VIEW nope;
DROP VIEW IF EXISTS nope;
DROP MATERIALIZED VIEW nope;
DROP MATERIALIZED VIEW IF EXISTS nope;
CREATE FUNCTION ef() RETURNS int LANGUAGE sql AS 'SELECT 1';
CREATE FUNCTION ef() RETURNS int LANGUAGE sql AS 'SELECT 1';
DROP FUNCTION nope();
DROP FUNCTION IF EXISTS nope();
DROP FUNCTION nope(int, text);
DROP PROCEDURE nope();
DROP PROCEDURE IF EXISTS nope();
CREATE ROLE w6m_er;
CREATE ROLE w6m_er;
DROP ROLE w6m_nope;
DROP ROLE IF EXISTS w6m_nope;
CREATE TYPE et AS ENUM ('a');
CREATE TYPE et AS ENUM ('a');
DROP TYPE nope;
DROP TYPE IF EXISTS nope;
CREATE DOMAIN ed AS int;
CREATE DOMAIN ed AS int;
DROP DOMAIN nope;
DROP DOMAIN IF EXISTS nope;
ALTER TABLE e ADD COLUMN a int;
ALTER TABLE e ADD COLUMN IF NOT EXISTS a int;
ALTER TABLE e DROP COLUMN nope;
ALTER TABLE e DROP COLUMN IF EXISTS nope;
ALTER TABLE nope ADD COLUMN x int;
ALTER TABLE IF EXISTS nope ADD COLUMN x int;
DROP TRIGGER nope ON e;
DROP TRIGGER IF EXISTS nope ON e;
ALTER TABLE e DROP CONSTRAINT nope;
ALTER TABLE e DROP CONSTRAINT IF EXISTS nope;
DROP POLICY nope ON e;
DROP POLICY IF EXISTS nope ON e;
DROP RULE nope ON e;
DROP RULE IF EXISTS nope ON e;
CREATE TABLE e2 (a int, a int);
ALTER TABLE e RENAME COLUMN nope TO x;
ALTER TABLE e RENAME TO e;
DROP TRIGGER nope ON nope;

-- program drop_cascade
CREATE TABLE dc (a int PRIMARY KEY);
CREATE VIEW dcv AS SELECT * FROM dc;
DROP TABLE dc;
DROP TABLE dc CASCADE;
CREATE TABLE dc (a int PRIMARY KEY);
CREATE VIEW v1 AS SELECT * FROM dc;
CREATE VIEW v2 AS SELECT * FROM dc;
DROP TABLE dc;
DROP TABLE dc CASCADE;
CREATE TABLE dp (id int PRIMARY KEY);
CREATE TABLE dch (pid int REFERENCES dp);
DROP TABLE dp;
DROP TABLE dp CASCADE;
CREATE SCHEMA ds;
CREATE TABLE ds.a (x int);
CREATE TABLE ds.b (x int);
DROP SCHEMA ds;
DROP SCHEMA ds CASCADE;
CREATE TABLE dcol (a int, b int);
CREATE VIEW dcolv AS SELECT b FROM dcol;
ALTER TABLE dcol DROP COLUMN b;
ALTER TABLE dcol DROP COLUMN b CASCADE;

-- program raise
DO $$ BEGIN RAISE NOTICE 'n %', 1; END $$;
DO $$ BEGIN RAISE WARNING 'w'; END $$;
DO $$ BEGIN RAISE INFO 'i'; END $$;
DO $$ BEGIN RAISE LOG 'l'; END $$;
DO $$ BEGIN RAISE DEBUG 'd'; END $$;
SET client_min_messages = debug1;
DO $$ BEGIN RAISE DEBUG 'd'; RAISE LOG 'l'; END $$;
SET client_min_messages = log;
DO $$ BEGIN RAISE DEBUG 'd'; RAISE LOG 'l'; END $$;
SET client_min_messages = warning;
DO $$ BEGIN RAISE NOTICE 'hidden'; RAISE WARNING 'shown'; RAISE INFO 'info'; END $$;
SET client_min_messages = error;
DO $$ BEGIN RAISE WARNING 'hidden'; RAISE INFO 'info'; END $$;
RESET client_min_messages;
DO $$ BEGIN RAISE NOTICE 'a'; RAISE NOTICE 'b' USING DETAIL = 'dd', HINT = 'hh'; END $$;
DO $$ BEGIN RAISE EXCEPTION 'boom %', 42 USING DETAIL = 'd', HINT = 'h', ERRCODE = '22012'; END $$;
DO $$ BEGIN RAISE NOTICE 'first'; RAISE EXCEPTION 'then fail'; END $$;
DO $$ BEGIN RAISE EXCEPTION USING MESSAGE = 'm', COLUMN = 'c', CONSTRAINT = 'n', DATATYPE = 'd', TABLE = 't', SCHEMA = 's'; END $$;
DO $$ BEGIN RAISE unique_violation; END $$;
DO $$ BEGIN RAISE SQLSTATE '22000'; END $$;
DO $$
BEGIN
  RAISE NOTICE 'line two';
END $$;
CREATE FUNCTION f() RETURNS void LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE 'in f'; END $$;
SELECT f();
CREATE FUNCTION g(x int) RETURNS int LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE 'g %', x; RETURN x; END $$;
SELECT g(1), g(2);
DO $$ BEGIN RAISE NOTICE '%', repeat('x', 300); END $$;
DO $$ DECLARE i int; BEGIN FOR i IN 1..12 LOOP RAISE NOTICE 'n%', i; END LOOP; END $$;
DO $$ BEGIN PERFORM 1/0; END $$;
DO $$ BEGIN ASSERT 1 = 2, 'nope'; END $$;
DO $$ BEGIN ASSERT 1 = 2; END $$;
CREATE TABLE rt (a int PRIMARY KEY);
DO $$ BEGIN INSERT INTO rt VALUES (1); INSERT INTO rt VALUES (1); END $$;

-- program transactions
BEGIN;
SELECT 1/0;
SELECT 1;
ROLLBACK;
COMMIT;
ROLLBACK;
BEGIN;
BEGIN;
COMMIT;
SAVEPOINT x;
RELEASE SAVEPOINT nope;
BEGIN;
ROLLBACK TO SAVEPOINT nope;
ROLLBACK;
BEGIN;
SELECT 1/0;
COMMIT;
SET LOCAL lock_timeout = 1;
BEGIN READ ONLY;
CREATE TABLE ro (a int);
ROLLBACK;

-- program locks
CREATE TABLE lk (a int PRIMARY KEY, b int);
INSERT INTO lk VALUES (1, 1), (2, 2);
BEGIN;
UPDATE lk SET b = 10 WHERE a = 1;
@2 SELECT * FROM lk WHERE a = 1 FOR UPDATE NOWAIT;
@2 BEGIN;
@2 LOCK TABLE lk IN ACCESS EXCLUSIVE MODE NOWAIT;
@2 ROLLBACK;
ROLLBACK;
@2 BEGIN ISOLATION LEVEL REPEATABLE READ;
@2 SELECT * FROM lk WHERE a = 2;
UPDATE lk SET b = 20 WHERE a = 2;
@2 UPDATE lk SET b = 21 WHERE a = 2;
@2 ROLLBACK;
BEGIN ISOLATION LEVEL SERIALIZABLE;
SELECT sum(b) FROM lk;
@2 BEGIN ISOLATION LEVEL SERIALIZABLE;
@2 SELECT sum(b) FROM lk;
UPDATE lk SET b = b + 1 WHERE a = 1;
-- # ZPM finds the pivot at the write; PostgreSQL at COMMIT.
-- skip
@2 UPDATE lk SET b = b + 1 WHERE a = 2;
COMMIT;
-- skip
@2 COMMIT;

-- program identifiers
SELECT 1 AS abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz;
CREATE TABLE ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMNOP (a int);
SELECT "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx""y" FROM (SELECT 1 AS "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx") s;

-- program roles
CREATE ROLE w6m_dr;
CREATE TABLE w6m_t (a int);
ALTER TABLE w6m_t OWNER TO w6m_dr;
-- # The DETAIL lines (owner of table w6m_t ...) are not built yet.
-- fields SVCM
DROP ROLE w6m_dr;
DROP ROLE pg_monitor;
DROP TABLE w6m_t;
DROP ROLE w6m_dr;

-- program pg_input
-- # PostgreSQL 16's soft input checks: the input function's error is the
-- # result, not the statement's; other errors stay hard.
SELECT pg_input_is_valid('34', 'int4');
SELECT pg_input_is_valid('asdf', 'int4');
SELECT pg_input_is_valid(NULL, 'int4');
SELECT * FROM pg_input_error_info('1000000000000', 'int4');
SELECT * FROM pg_input_error_info('34', 'int4');
SELECT * FROM pg_input_error_info('100000', 'int2');
SELECT * FROM pg_input_error_info('1e400000', 'numeric');
SELECT * FROM pg_input_error_info('1234.567', 'numeric(7,4)');
SELECT pg_input_is_valid('1234.567', 'numeric(8,4)');
SELECT * FROM pg_input_error_info('0x1234.567', 'numeric');
SELECT * FROM pg_input_error_info('{1,zed}', 'integer[]');
SELECT pg_input_is_valid('{1,2', 'integer[]');
SELECT * FROM pg_input_error_info('abcde', 'varchar(4)');
SELECT * FROM pg_input_error_info('abcde', 'char(4)');
SELECT * FROM pg_input_error_info('junk', 'bool');
SELECT * FROM pg_input_error_info('1e1000', 'float8');
SELECT * FROM pg_input_error_info('2018-13-01', 'date');
SELECT * FROM pg_input_error_info('garbage', 'timestamptz');
SELECT * FROM pg_input_error_info('{"a":1', 'json');
SELECT * FROM pg_input_error_info('11', 'uuid');
SELECT * FROM pg_input_error_info('01', 'bit(3)');
SELECT message FROM pg_input_error_info('x', 'pg_catalog.int8');
SELECT pg_input_error_info('x', 'int4');
SELECT (pg_input_error_info('x', 'int4')).sql_error_code;
CREATE DOMAIN positiveint AS int4 CHECK (VALUE > 0);
SELECT pg_input_is_valid('1', 'positiveint');
SELECT * FROM pg_input_error_info('-1', 'positiveint');
SELECT * FROM pg_input_error_info('junk', 'positiveint');
CREATE TYPE rainbow AS ENUM ('red', 'orange');
SELECT * FROM pg_input_error_info('mauve', 'rainbow');
CREATE TABLE pi (str text);
INSERT INTO pi VALUES ('1'), ('x'), (NULL), ('99999999999');
SELECT str, pg_input_is_valid(str, 'int4') AS ok, errinfo.sql_error_code FROM pi, LATERAL pg_input_error_info(str, 'int4') AS errinfo;
-- # Input functions' own messages.
SELECT * FROM pg_input_error_info('01010Z01', 'bit(8)');
SELECT * FROM pg_input_error_info('x01010Z01', 'varbit');
SELECT * FROM pg_input_error_info(E'\\xDeAdBeE', 'bytea');
SELECT * FROM pg_input_error_info(E'\\xDeAdBeEx', 'bytea');
SELECT * FROM pg_input_error_info(E'foo\\99bar', 'bytea');
SELECT * FROM pg_input_error_info('192.168.198.200/24', 'cidr');
SELECT * FROM pg_input_error_info('{0, 0, 0}', 'line');
SELECT * FROM pg_input_error_info('(1, 1), (1, 1e400)', 'line');
SELECT * FROM pg_input_error_info('''''', 'tsvector');
SELECT * FROM pg_input_error_info('foo!', 'tsquery');
SELECT * FROM pg_input_error_info('a <100000> b', 'tsquery');
SELECT * FROM pg_input_error_info('{"a":1e1000000}', 'jsonb');
SELECT * FROM pg_input_error_info('6874898-01-01', 'date');
SELECT * FROM pg_input_error_info('garbage', 'timestamp');
SELECT * FROM pg_input_error_info('2001-01-01 00:00 Nehwon/Lankhmar', 'timestamptz');
-- # Zone names need the server's zone database (none in the contract).
-- skip
SELECT pg_input_is_valid('15:36:39 America/New_York', 'time');
-- skip
SELECT * FROM pg_input_error_info('15:36:39 America/New_York', 'timetz');
-- skip
SELECT pg_input_is_valid('2003-03-07 15:36:39 America/New_York', 'timetz');
SELECT * FROM pg_input_error_info('(1,4', 'int4range');
SELECT * FROM pg_input_error_info('(4,1)', 'int4range');
SELECT * FROM pg_input_error_info('(4,zed)', 'int4range');
SELECT * FROM pg_input_error_info('[2000-01-01,5874897-12-31]', 'daterange');
SELECT * FROM pg_input_error_info('{[1,2], [4,5]', 'int4multirange');
SELECT * FROM pg_input_error_info('{[1,2], [4,zed]}', 'int4multirange');
SELECT * FROM pg_input_error_info('{,}', 'int4multirange');
CREATE TYPE complex AS (r float8, i float8);
SELECT * FROM pg_input_error_info('(1,zed)', 'complex');
SELECT * FROM pg_input_error_info('(1,1e400)', 'complex');
SELECT message FROM pg_input_error_info('<value>one</', 'xml');
SELECT message FROM pg_input_error_info('<?xml version="1.0" standalone="y"?><foo/>', 'xml');
SELECT * FROM pg_input_error_info(repeat('too_long', 32), 'rainbow');
-- # A domain CHECK expression's own error is hard.
CREATE DOMAIN weirdfloat AS float8 CHECK ((1 / value) < 10);
SELECT * FROM pg_input_error_info('0.01', 'weirdfloat');
SELECT * FROM pg_input_error_info('0', 'weirdfloat');
-- # Hard errors: ZPM resolves the type name while binding (no RowDescription).
-- skip
SELECT pg_input_is_valid('1', 'no_such_type');
-- skip
SELECT pg_input_is_valid('1', 'int4 int4');
-- program datetime_input
-- # time_in / timestamp_in name their type "time" / "timestamp".
SELECT 'garbage'::timestamp;
SELECT 'T04'::time;
SELECT 'garbage'::timetz;
SELECT '2001-01-01 00:00 Nehwon/Lankhmar'::timestamptz;
SELECT timestamp '2001-01-01 00:00' AT TIME ZONE 'Nehwon/Lankhmar';
SELECT '1 day 1 day'::interval;
SELECT '2147483648 days'::interval;
SELECT '2147483647 years 12 months'::interval;
