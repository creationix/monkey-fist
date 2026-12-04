-- @require $platform IN ('ios', 'android') : Choose iPhone and iPad, or Android.
-- @require CASE WHEN typeof($email) = 'text' THEN length(trim($email)) BETWEEN 6 AND 254 AND trim($email) LIKE '%_@_%._%' AND instr(trim($email), ' ') = 0 ELSE 0 END : Enter an email address, like name@example.com.
-- @require (SELECT count(*) FROM beta_requests WHERE visitor = $_visitor AND at > datetime('now', '-1 day')) < 10 : That's a lot of requests from one browser today. Email tim@creationix.com instead.
-- @require (SELECT count(*) FROM beta_requests WHERE status = 'new') < 2000 : The beta list is full for now. Email tim@creationix.com instead.
-- Asks to test the app on one platform. Anyone can call this, so it's held to the
-- limits above. Asking again with the same address changes nothing, and the answer
-- is the same either way: it never tells a caller what's already on the list.
INSERT INTO beta_requests (visitor, platform, email)
VALUES ($_visitor, $platform, lower(trim($email)))
-- A repeat still counts as one change (status = status), so the answer is the same.
ON CONFLICT (platform, email) DO UPDATE SET status = status;

SELECT 1 AS ok;
