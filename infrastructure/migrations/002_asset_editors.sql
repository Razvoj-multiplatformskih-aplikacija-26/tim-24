CREATE TABLE asset_editors (
 asset_id text NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
 user_id text NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 PRIMARY KEY(asset_id, user_id)
);
CREATE INDEX asset_editors_user ON asset_editors(user_id, asset_id);
INSERT INTO schema_migrations(version) VALUES(2);
