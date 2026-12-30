ALTER TABLE applications ADD COLUMN staged_at INTEGER;
UPDATE applications SET staged_at = unixepoch() WHERE stage != '';
