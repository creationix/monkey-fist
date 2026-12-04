-- @require $platform IN ('android', 'ios', 'web') : Choose which version it's about.
-- @require CASE WHEN typeof($words) = 'text' THEN length(trim($words)) BETWEEN 1 AND 4000 ELSE 0 END : Write something first (at most 4000 letters).
-- @require CASE WHEN typeof($email) = 'text' THEN trim($email) = '' OR (length(trim($email)) <= 254 AND trim($email) LIKE '%_@_%._%' AND instr(trim($email), ' ') = 0) ELSE 0 END : That email address doesn't look right. Leave it empty if you'd rather not give one.
-- @require CASE WHEN typeof($device) = 'text' THEN length($device) <= 600 ELSE 0 END : The device description is too long.
-- @require (SELECT count(*) FROM feedback WHERE visitor = $_visitor AND at > datetime('now', '-1 hour')) < 20 : That's a lot of feedback in one hour. Thank you! Try again a little later.
-- @require (SELECT count(*) FROM feedback WHERE done = 0) < 5000 : The feedback box is full until it's read. Email tim@creationix.com instead.
-- Keeps one piece of feedback for the owner to read. Anyone can call this, so it's held
-- to the limits above.
INSERT INTO feedback (visitor, platform, words, email, device)
VALUES ($_visitor, $platform, trim($words), lower(trim($email)), $device);

SELECT 1 AS ok;
