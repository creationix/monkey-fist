-- Finished levels, sent by the web game and the apps when sharing is on (the switch in
-- Settings): which level, each move with its time, and the result. No name, no account,
-- and nothing about the browser or device that sent it. Only the project's owner can
-- read them (plays.sql).
CREATE TABLE plays (
  -- A random id the game makes for each play.
  id TEXT PRIMARY KEY,
  at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  -- The version it was played on: the web game's commit, or an app's version and platform.
  build TEXT NOT NULL,
  -- 'web', 'test' (an app installed by hand, or from TestFlight) or 'store'.
  channel TEXT NOT NULL,
  -- The play, as JSON: the set's code and the level, the moves, and the result.
  log TEXT NOT NULL
);
CREATE INDEX plays_at ON plays (at);
