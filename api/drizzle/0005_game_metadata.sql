CREATE TABLE game_metadata (
 game_id TEXT PRIMARY KEY REFERENCES games(id),
 token_generation INTEGER NOT NULL DEFAULT 0,
 latest_version TEXT NOT NULL DEFAULT '',
 latest_build TEXT NOT NULL DEFAULT '',
 updated_at INTEGER NOT NULL DEFAULT 0
);
