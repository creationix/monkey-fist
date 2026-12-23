-- @owner
-- The finished levels players shared, oldest first, 100 at a time: ask again with the
-- last one's n. Read with `node agent.mjs --sql monkey-fist plays '{"after": 0}'`.
SELECT rowid AS n, * FROM plays WHERE rowid > $after ORDER BY rowid LIMIT 100;
