-- @owner
-- Every request to test the apps, new ones first, then newest first. Only the
-- project's owner, signed in, can call this.
SELECT id, platform, email, at, status
FROM beta_requests
ORDER BY status = 'new' DESC, id DESC
LIMIT 5000;
