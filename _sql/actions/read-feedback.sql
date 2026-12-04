-- @owner
-- All feedback, unread first, then newest first. Only the project's owner, signed in, can
-- call this. `sender` groups what one browser sent without showing who it is.
SELECT id, platform, words, email, device, at, done, substr(visitor, -6) AS sender
FROM feedback
ORDER BY done, id DESC
LIMIT 2000;
