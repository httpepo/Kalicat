CREATE TABLE replies (
  message_id     TEXT    PRIMARY KEY,
  application_id INTEGER NOT NULL REFERENCES applications(id) ON DELETE CASCADE,
  kind           TEXT    NOT NULL,
  subject        TEXT    NOT NULL,
  sender         TEXT    NOT NULL,
  received_at    INTEGER NOT NULL
);
CREATE INDEX replies_application ON replies (application_id, received_at);
