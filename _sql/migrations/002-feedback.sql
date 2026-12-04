-- Feedback from testers and players, sent from feedback/ (which Play's closed test links
-- to as its feedback URL, with ?platform=android). Only the project's owner can read it,
-- signed in, on testers/. Nothing here is shown to anyone else.
CREATE TABLE feedback (
  id INTEGER PRIMARY KEY,
  -- The browser that sent it, for the rate limit only.
  visitor TEXT NOT NULL,
  -- 'android', 'ios' or 'web': which version it's about.
  platform TEXT NOT NULL,
  -- What they wrote, up to 4000 letters.
  words TEXT NOT NULL,
  -- An address to reply to, or '' when they'd rather not give one.
  email TEXT NOT NULL DEFAULT '',
  -- The browser's own description of itself, to help find a problem.
  device TEXT NOT NULL DEFAULT '',
  at TEXT NOT NULL DEFAULT (datetime('now')),
  -- 0 until the owner has read it.
  done INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX feedback_visitor ON feedback (visitor, at);
