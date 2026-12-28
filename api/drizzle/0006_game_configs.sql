CREATE TABLE game_configs (
 game_id TEXT NOT NULL REFERENCES games(id),
 bundle_id TEXT NOT NULL,
 token_hash TEXT NOT NULL,
 PRIMARY KEY (game_id,bundle_id)
);
