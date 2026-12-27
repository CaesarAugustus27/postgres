--
-- Tests for disabling and dropping enum values
--

CREATE SCHEMA enum_drop_value;
SET search_path = enum_drop_value;

-- Values added in the middle get odd OIDs, so that comparisons have to look at
-- the pg_enum rows; see enum_cmp_internal()
CREATE TYPE legion_rank AS ENUM ('tiro', 'miles', 'centurio', 'tribunus');
ALTER TYPE legion_rank ADD VALUE 'optio' AFTER 'miles';
SELECT enumlabel, oid::int8 % 2 AS odd FROM pg_enum
  WHERE enumtypid = 'legion_rank'::regtype ORDER BY enumsortorder;

-- Show the state of a type, hiding the OIDs in labels of dropped values
CREATE FUNCTION show_values(t regtype)
  RETURNS TABLE (label text, status "char", oldlabel name) LANGUAGE sql
  AS $$ SELECT regexp_replace(enumlabel, '\d+', 'NNN'), enumstatus, enumoldlabel
        FROM pg_enum WHERE enumtypid = t ORDER BY enumsortorder $$;

--
-- Disabling
--
CREATE TABLE legionaries (id int PRIMARY KEY, r legion_rank);
INSERT INTO legionaries
  SELECT i, (enum_range(NULL::legion_rank))[1 + i % 5]
  FROM generate_series(1, 5000) i;
-- without deduplication, we get non-leaf pages with few rows
CREATE INDEX legionaries_r_idx ON legionaries (r) WITH (deduplicate_items = off);

ALTER TYPE legion_rank DISABLE VALUE 'princeps';  -- fail
ALTER TYPE legion_rank DISABLE VALUE 'optio';
ALTER TYPE legion_rank DISABLE VALUE 'optio';  -- no-op
SELECT * FROM show_values('legion_rank');

-- not accepted as input
SELECT 'optio'::legion_rank;
SELECT ('opt' || 'io')::legion_rank;
SELECT '{miles,optio}'::legion_rank[];
SELECT pg_input_is_valid('optio', 'legion_rank'),
       pg_input_is_valid('miles', 'legion_rank');
INSERT INTO legionaries VALUES (0, 'optio');

-- not listed
SELECT enum_range(NULL::legion_rank);
SELECT enum_range('miles'::legion_rank, NULL);
SELECT enum_range(r, NULL), enum_range(NULL, r) FROM legionaries WHERE id = 2;
BEGIN;
ALTER TYPE legion_rank DISABLE VALUE 'tiro';
ALTER TYPE legion_rank DISABLE VALUE 'tribunus';
SELECT enum_first(NULL::legion_rank), enum_last(NULL::legion_rank);
ROLLBACK;

-- existing data is unaffected
SELECT r, count(*) FROM legionaries GROUP BY r ORDER BY r;
UPDATE legionaries SET id = -id WHERE id = 2 RETURNING *;
SELECT count(*) FROM legionaries WHERE r::text = 'optio';
SELECT count(*) FROM legionaries
  WHERE r <> ALL (enum_range(NULL::legion_rank));

-- the label is still taken, and can be renamed
ALTER TYPE legion_rank ADD VALUE 'optio';
ALTER TYPE legion_rank ADD VALUE IF NOT EXISTS 'optio';
BEGIN;
ALTER TYPE legion_rank RENAME VALUE 'optio' TO 'signifer';
SELECT r FROM legionaries WHERE id = -2;
SELECT 'signifer'::legion_rank;
ROLLBACK;

ALTER TYPE legion_rank ENABLE VALUE 'optio';
SELECT 'optio'::legion_rank;
SELECT * FROM show_values('legion_rank');

-- cached plans must notice
PREPARE promote(int) AS INSERT INTO legionaries VALUES ($1, 'optio') RETURNING *;
PREPARE promote_many(int) AS
  SELECT $1, unnest('{miles,optio}'::legion_rank[]);
CREATE FUNCTION get_optio() RETURNS legion_rank LANGUAGE plpgsql
  AS $$ BEGIN RETURN 'optio'; END $$;
CREATE FUNCTION inlined_optio() RETURNS legion_rank LANGUAGE sql
  AS $$ SELECT 'optio'::legion_rank $$;
PREPARE promote_inlined AS SELECT inlined_optio();
EXECUTE promote(10001);
EXECUTE promote_many(1);
EXECUTE promote_inlined;
SELECT get_optio();
ALTER TYPE legion_rank DISABLE VALUE 'optio';
EXECUTE promote(10002);
EXECUTE promote_many(1);
EXECUTE promote_inlined;
SELECT get_optio();
ALTER TYPE legion_rank ENABLE VALUE 'optio';
EXECUTE promote(10002);
DEALLOCATE promote_many;
DEALLOCATE promote_inlined;

--
-- Dropping: data
--
ALTER TYPE legion_rank DROP VALUE 'princeps';  -- fail
ALTER TYPE legion_rank DROP VALUE 'optio';  -- fail

-- all sorts of containers
CREATE DOMAIN officer AS legion_rank CHECK (VALUE > 'miles');
CREATE TYPE posting AS (camp text, r legion_rank);
CREATE TYPE rank_range AS RANGE (subtype = legion_rank);
CREATE TABLE containers (
  plain legion_rank,
  arr legion_rank[],
  dom officer,
  comp posting,
  comparr posting[],
  rng rank_range,
  mrng rank_multirange,
  unrelated int[]
);
CREATE TABLE nested (whole_row containers, other text);
INSERT INTO containers VALUES
  ('miles', '{miles,NULL}', 'centurio', ROW('Vindobona', 'miles'),
   ARRAY[ROW('Carnuntum', 'tiro')::posting, NULL],
   '[miles,centurio]', '{[tiro,miles),(centurio,tribunus]}', '{1,2}');
INSERT INTO nested SELECT c, 'optio' FROM containers c;
UPDATE legionaries SET r = 'miles' WHERE r = 'optio';

BEGIN;
INSERT INTO containers (plain) VALUES ('optio');
INSERT INTO containers (arr) VALUES ('{{miles,tiro},{optio,tiro}}');
INSERT INTO containers (dom) VALUES ('optio');
INSERT INTO containers (comp) VALUES (ROW('Vindobona', 'optio'));
INSERT INTO containers (comparr) VALUES (ARRAY[ROW('Lugdunum', 'optio')::posting]);
INSERT INTO containers (rng) VALUES ('(,optio)');
INSERT INTO containers (mrng) VALUES ('{[tiro,miles),[optio,]}');
INSERT INTO nested SELECT c, '' FROM containers c;
CREATE MATERIALIZED VIEW census AS SELECT plain AS r FROM containers;
ALTER TYPE legion_rank DROP VALUE 'optio';  -- fail
ROLLBACK;

-- a "missing" value counts too, even if no row uses it anymore
BEGIN;
ALTER TABLE nested ADD COLUMN r legion_rank DEFAULT 'optio';
ALTER TABLE nested ALTER COLUMN r DROP DEFAULT;
SAVEPOINT s;
ALTER TYPE legion_rank DROP VALUE 'optio';  -- fail
ROLLBACK TO s;
UPDATE nested SET r = 'miles';
ALTER TYPE legion_rank DROP VALUE 'optio';  -- fail
ROLLBACK;

--
-- Dropping: stored expressions
--
CREATE VIEW optiones AS SELECT * FROM legionaries WHERE r = 'optio';
CREATE VIEW juniors AS
  SELECT * FROM legionaries WHERE r = ANY ('{miles,optio}'::legion_rank[]);
CREATE FUNCTION is_optio(legion_rank DEFAULT 'optio') RETURNS bool
  LANGUAGE sql RETURN $1 = 'optio';
CREATE TABLE exprs (
  r legion_rank DEFAULT 'optio',
  r2 legion_rank CHECK (r2 <> 'optio'),
  p posting DEFAULT ROW('Aquincum', 'optio')
);
CREATE INDEX exprs_idx ON exprs (r2) WHERE r2 > 'optio';
CREATE DOMAIN rank_or_optio AS legion_rank DEFAULT 'optio';
CREATE STATISTICS exprs_stat ON (r = 'optio'), (r2 = 'optio') FROM exprs;
SELECT pg_describe_object(classid, objid, objsubid) AS obj, deptype,
       pg_describe_object(refclassid, refobjid, refobjsubid) AS ref
  FROM pg_depend
  WHERE refclassid = 'pg_enum'::regclass AND
        refobjid IN (SELECT oid FROM pg_enum
                     WHERE enumtypid = 'legion_rank'::regtype)
  ORDER BY 1, 3;

ALTER TYPE legion_rank DROP VALUE 'optio';  -- fail
ALTER TYPE legion_rank DROP VALUE 'optio' RESTRICT;  -- fail
BEGIN;
ALTER TYPE legion_rank DROP VALUE 'optio' CASCADE;
\d exprs
ROLLBACK;
DROP VIEW optiones, juniors;
DROP FUNCTION is_optio;
DROP TABLE exprs;
DROP DOMAIN rank_or_optio;

-- Constants of a composite type can be unreadable while the type is being
-- altered.  Looking for enum values in them must not get in the way of the
-- proper error message.
CREATE TYPE guard AS (r legion_rank, n int);
CREATE FUNCTION guard_size(g guard DEFAULT '(miles,8)') RETURNS int
  LANGUAGE sql AS $$ SELECT g.n $$;
ALTER TYPE guard ALTER ATTRIBUTE n TYPE text;  -- fail
DROP FUNCTION guard_size;
DROP TYPE guard;

-- CASCADE applies to expressions only, not to rows and partitions
CREATE TABLE by_rank (r legion_rank, id int) PARTITION BY LIST (r);
CREATE TABLE by_rank_1 PARTITION OF by_rank FOR VALUES IN ('tiro', 'miles');
CREATE TABLE by_rank_2 PARTITION OF by_rank FOR VALUES IN ('optio', NULL);
CREATE TABLE by_rank_range (r legion_rank, id int) PARTITION BY RANGE (id, r);
CREATE TABLE by_rank_range_1 PARTITION OF by_rank_range
  FOR VALUES FROM (0, MINVALUE) TO (100, 'optio');
CREATE TABLE by_rank_range_2 PARTITION OF by_rank_range
  FOR VALUES FROM (100, 'optio') TO (200, 'miles');
CREATE TABLE by_rank_range_3 PARTITION OF by_rank_range DEFAULT;
CREATE FUNCTION rank_of(text) RETURNS legion_rank IMMUTABLE LANGUAGE plpgsql
  AS $$ BEGIN RETURN $1; END $$;
CREATE TABLE by_rank_expr (r text) PARTITION BY LIST (rank_of(r));
CREATE TABLE by_rank_expr_1 PARTITION OF by_rank_expr FOR VALUES IN ('optio');
ALTER TYPE legion_rank DROP VALUE 'optio' CASCADE;  -- fail
DROP TABLE by_rank_2, by_rank_range_1, by_rank_range_2, by_rank_expr;

--
-- Dropping for real
--
ALTER TYPE legion_rank DROP VALUE 'optio';
SELECT * FROM show_values('legion_rank');
SELECT enum_range(NULL::legion_rank);
SELECT 'optio'::legion_rank;
EXECUTE promote(10003);
DO $$
DECLARE
  l text;
BEGIN
  SELECT enumlabel INTO l FROM pg_enum
    WHERE enumtypid = 'legion_rank'::regtype AND enumstatus = 'x';
  -- the placeholder label is of no use for anything
  ASSERT NOT pg_input_is_valid(l, 'legion_rank');
  BEGIN
    EXECUTE format('ALTER TYPE legion_rank ENABLE VALUE %L', l);
  EXCEPTION WHEN invalid_parameter_value THEN
    RAISE NOTICE 'cannot enable';
  END;
  BEGIN
    EXECUTE format('ALTER TYPE legion_rank RENAME VALUE %L TO ''optio''', l);
  EXCEPTION WHEN invalid_parameter_value THEN
    RAISE NOTICE 'cannot rename';
  END;
  BEGIN
    EXECUTE format('ALTER TYPE legion_rank ADD VALUE ''optio'' AFTER %L', l);
  EXCEPTION WHEN invalid_parameter_value THEN
    RAISE NOTICE 'cannot use as neighbor';
  END;
END $$;
ALTER TYPE legion_rank DROP VALUE 'optio';  -- fail
ALTER TYPE legion_rank ENABLE VALUE 'optio';  -- fail

-- The index still contains the value in its non-leaf pages, even after VACUUM
-- has removed it from the leaf pages.  Searches and insertions that encounter
-- it there have to work.
VACUUM legionaries;
SET enable_seqscan = off;
SET enable_bitmapscan = off;
SELECT r, count(*) FROM legionaries GROUP BY r ORDER BY r;
SELECT count(*) FROM legionaries WHERE r = 'centurio';
INSERT INTO legionaries
  SELECT i, (enum_range(NULL::legion_rank))[1 + i % 4]
  FROM generate_series(20001, 20100) i;
RESET enable_seqscan;
RESET enable_bitmapscan;

-- The label can be used for a new value, in another place
ALTER TYPE legion_rank ADD VALUE 'optio' BEFORE 'miles';
SELECT enum_range(NULL::legion_rank);
INSERT INTO legionaries VALUES (30000, 'optio');
SET enable_seqscan = off;
SELECT count(*) FROM legionaries WHERE r < 'miles';
SELECT count(*) FROM legionaries WHERE r = 'optio';
RESET enable_seqscan;
DELETE FROM legionaries WHERE id = 30000;
ALTER TYPE legion_rank DROP VALUE 'optio';
SELECT * FROM show_values('legion_rank');

-- psql shows disabled values, but not dropped ones
BEGIN;
CREATE ROLE regress_enum_user;
GRANT ALL ON SCHEMA enum_drop_value TO regress_enum_user;
ALTER TYPE legion_rank OWNER TO regress_enum_user;
ALTER TYPE legion_rank DISABLE VALUE 'tribunus';
\dT+ legion_rank
ROLLBACK;

-- Dropping can be rolled back
BEGIN;
ALTER TYPE legion_rank DROP VALUE 'tribunus';  -- fail
ROLLBACK;
BEGIN;
UPDATE legionaries SET r = 'centurio' WHERE r = 'tribunus';
UPDATE containers SET mrng = NULL;
DELETE FROM nested;
ALTER TYPE legion_rank DROP VALUE 'tribunus';
SELECT enum_range(NULL::legion_rank);
ROLLBACK;
SELECT enum_range(NULL::legion_rank);

-- Must be owner
CREATE ROLE regress_enum_user;
SET ROLE regress_enum_user;
ALTER TYPE legion_rank DISABLE VALUE 'tribunus';  -- fail
ALTER TYPE legion_rank DROP VALUE 'tribunus';  -- fail
RESET ROLE;
DROP ROLE regress_enum_user;

-- All values can go away
CREATE TYPE one_value AS ENUM ('unus');
ALTER TYPE one_value DROP VALUE 'unus';
SELECT enum_range(NULL::one_value);
SELECT enum_first(NULL::one_value);
DROP TYPE one_value;

-- Leave the type with a disabled value that's in use, both in data and in a
-- matview, so that tests of pg_dump and pg_upgrade have to cope with it
CREATE TABLE rank_defaults (r legion_rank DEFAULT 'tribunus');
CREATE MATERIALIZED VIEW tribunes AS
  SELECT id FROM legionaries WHERE r = 'tribunus' WITH NO DATA;
ALTER TYPE legion_rank DISABLE VALUE 'tribunus';
DEALLOCATE promote;
DROP FUNCTION get_optio, inlined_optio;
