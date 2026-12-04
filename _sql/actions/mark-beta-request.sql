-- @owner
-- @require $status IN ('new', 'invited', 'declined') : Mark it new, invited or declined.
-- Marks one request as handled (or new again). Nothing is ever deleted here.
UPDATE beta_requests SET status = $status WHERE id = $id;
SELECT id, status FROM beta_requests WHERE id = $id;
