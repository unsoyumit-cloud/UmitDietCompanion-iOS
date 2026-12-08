CREATE TABLE IF NOT EXISTS ai_daily_usage (
  uid TEXT NOT NULL,
  day TEXT NOT NULL,
  used INTEGER NOT NULL CHECK (used >= 0 AND used <= 10),
  PRIMARY KEY (uid, day)
);
