-- @owner
-- @require $done IN (0, 1) : Mark it read (1) or unread (0).
-- Marks one piece of feedback read or unread. Nothing is ever deleted here.
UPDATE feedback SET done = $done WHERE id = $id;
SELECT id, done FROM feedback WHERE id = $id;
