# Test ALTER TYPE ... DISABLE VALUE / DROP VALUE against concurrent uses of the
# value.

setup
{
  CREATE TYPE legion_rank AS ENUM ('miles', 'optio', 'centurio');
  CREATE TABLE legionaries (name text, r legion_rank);
  INSERT INTO legionaries VALUES ('Gaius', 'miles'), ('Lucius', 'centurio');
}

teardown
{
  DROP TYPE legion_rank CASCADE;
  DROP TABLE legionaries;
  DROP TABLE IF EXISTS recruits;
  DROP VIEW IF EXISTS optiones;
}

session s1
setup		{ SET client_min_messages = 'WARNING'; }
step s1b	{ BEGIN; }
step s1brr	{ BEGIN ISOLATION LEVEL REPEATABLE READ; }
step s1ins	{ INSERT INTO legionaries VALUES ('Marcus', 'optio'); }
step s1create	{ CREATE TABLE recruits (r) AS SELECT ARRAY['miles', 'optio']::legion_rank[]; }
step s1view	{ CREATE VIEW optiones AS SELECT * FROM legionaries WHERE r = 'optio'; }
step s1temp	{ CREATE TEMP TABLE backup AS SELECT 'optio'::legion_rank AS r; }
step s1droptemp	{ DROP TABLE backup; }
step s1prep	{ PREPARE p AS INSERT INTO legionaries VALUES ('Titus', 'optio'); }
step s1exec	{ EXECUTE p; }
step s1sel	{ SELECT * FROM legionaries ORDER BY name; }
step s1c	{ COMMIT; }
step s1r	{ ROLLBACK; }
teardown	{ DEALLOCATE ALL; DROP TABLE IF EXISTS backup; }

session s2
step s2b	{ BEGIN; }
step s2del	{ DELETE FROM legionaries WHERE r::text = 'optio'; }
step s2disable	{ ALTER TYPE legion_rank DISABLE VALUE 'optio'; }
step s2drop	{ ALTER TYPE legion_rank DROP VALUE 'optio'; }
step s2c	{ COMMIT; }

# DROP VALUE has to wait for uncommitted rows, in existing and in new tables
permutation s1b s1ins s2drop s1c
permutation s1b s1ins s2drop s1r
permutation s1b s1create s2drop s1c

# Same for objects containing the value in an expression
permutation s1b s1view s2drop s1c
permutation s2b s2drop s1view s2c

# Uses that come after DROP VALUE has to notice, also if they started before
permutation s2b s2drop s1ins s2c
permutation s1prep s1exec s2del s2b s2drop s1exec s2c s1sel
permutation s1prep s2disable s1exec

# An old snapshot can still see the value
permutation s1ins s1brr s1sel s2del s2drop s1sel s1c s1sel

# Can't look into temporary tables of other sessions
permutation s1temp s2drop s1droptemp s2drop
