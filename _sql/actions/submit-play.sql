-- @require length($id) BETWEEN 8 AND 64 AND length($build) <= 64 AND $channel IN ('web', 'test', 'store') : That isn't a play.
-- @require length($log) <= 30000 : That play is too long to send.
-- @require CASE WHEN json_valid($log) THEN json_extract($log, '$.set') LIKE 'J%' ELSE 0 END : Only Journey levels are kept.
-- @require (SELECT count(*) FROM plays WHERE at > datetime('now', '-1 day')) < 500 : That's enough for today.
-- @require (SELECT count(*) FROM plays WHERE at > datetime('now', '-60 days')) < 2000 : There are enough plays.
-- Keeps one finished level. Anyone can call this, the apps included, so it's held to the
-- limits above: at most 2,000 plays of 30,000 letters, 500 a day. A Custom set's code has its
-- seed, which a child may have typed their name into, so none is kept. Each send drops what's
-- older than 60 days. Sending the same play twice keeps it once.
DELETE FROM plays WHERE at < datetime('now', '-60 days') OR json_extract(log, '$.set') NOT LIKE 'J%';
INSERT INTO plays (id, build, channel, log) VALUES ($id, $build, $channel, $log) ON CONFLICT (id) DO NOTHING;
