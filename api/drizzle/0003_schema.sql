CREATE TABLE IF NOT EXISTS game_presence (
 game_id TEXT PRIMARY KEY REFERENCES games(id), last_seen_at INTEGER NOT NULL,
 last_reason TEXT NOT NULL, last_allowed INTEGER NOT NULL, checks_count INTEGER NOT NULL DEFAULT 0);
