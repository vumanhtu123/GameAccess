CREATE TABLE IF NOT EXISTS studio_games (
 game_id TEXT PRIMARY KEY REFERENCES games(id), key_hash TEXT NOT NULL UNIQUE,
 active_release_id TEXT, expires_at INTEGER, deleted_at INTEGER, revision INTEGER NOT NULL DEFAULT 0
);
--> statement-breakpoint
CREATE TABLE IF NOT EXISTS studio_releases (
 game_id TEXT NOT NULL REFERENCES games(id), release_id TEXT NOT NULL, app_id TEXT NOT NULL,
 version TEXT NOT NULL, build TEXT NOT NULL, uploaded_at INTEGER NOT NULL, expires_at INTEGER NOT NULL,
 PRIMARY KEY(game_id,release_id)
);
--> statement-breakpoint
CREATE INDEX IF NOT EXISTS studio_expiry ON studio_games(expires_at) WHERE deleted_at IS NULL;
