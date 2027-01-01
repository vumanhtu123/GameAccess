CREATE TABLE check_rate_limits (
 bucket_key TEXT PRIMARY KEY,
 window_start INTEGER NOT NULL,
 hits INTEGER NOT NULL CHECK(hits>=1),
 expires_at INTEGER NOT NULL
);
--> statement-breakpoint
CREATE INDEX check_rate_limits_expiry ON check_rate_limits(expires_at);
