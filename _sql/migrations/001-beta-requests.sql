-- Requests to test the apps before they're in the stores, sent from the home page's
-- iPhone and iPad and Android cards. Only the project's owner can read them, signed
-- in, on testers/. Nothing here is shown to anyone else.
CREATE TABLE beta_requests (
  id INTEGER PRIMARY KEY,
  -- The browser that sent it, for the rate limit only.
  visitor TEXT NOT NULL,
  -- 'ios' (a TestFlight invite) or 'android' (the Play closed test, which needs the
  -- Google account signed in on the phone).
  platform TEXT NOT NULL,
  -- Trimmed and lower-cased, so asking twice is one request.
  email TEXT NOT NULL,
  at TEXT NOT NULL DEFAULT (datetime('now')),
  -- 'new', then 'invited' or 'declined' as the owner handles it.
  status TEXT NOT NULL DEFAULT 'new',
  UNIQUE (platform, email)
);
CREATE INDEX beta_requests_visitor ON beta_requests (visitor, at);
