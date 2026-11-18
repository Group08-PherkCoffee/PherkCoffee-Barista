PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS schema_migrations (
  version INTEGER PRIMARY KEY,
  applied_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS accounts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  email TEXT NOT NULL UNIQUE,
  display_name TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS cafes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS staff (
  cafe_id INTEGER NOT NULL REFERENCES cafes(id),
  account_id INTEGER NOT NULL REFERENCES accounts(id),
  role TEXT NOT NULL CHECK (role IN ('manager', 'staff')),
  PRIMARY KEY (cafe_id, account_id)
);

-- Only a SHA-256 hash is stored. Raw bearer tokens never enter the database.
CREATE TABLE IF NOT EXISTS sessions (
  token_hash TEXT PRIMARY KEY,
  account_id INTEGER NOT NULL REFERENCES accounts(id),
  expires_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS memberships (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  cafe_id INTEGER NOT NULL REFERENCES cafes(id),
  account_id INTEGER NOT NULL REFERENCES accounts(id),
  points_balance INTEGER NOT NULL DEFAULT 0 CHECK (points_balance >= 0),
  UNIQUE (cafe_id, account_id),
  UNIQUE (id, cafe_id)
);

CREATE TABLE IF NOT EXISTS rewards (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  cafe_id INTEGER NOT NULL REFERENCES cafes(id),
  name TEXT NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 120),
  description TEXT CHECK (description IS NULL OR length(description) <= 500),
  points_cost INTEGER NOT NULL CHECK (points_cost > 0),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (id, cafe_id)
);

CREATE INDEX IF NOT EXISTS rewards_cafe_status_idx
  ON rewards (cafe_id, is_active, id);

CREATE TABLE IF NOT EXISTS redemption_requests (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  cafe_id INTEGER NOT NULL,
  membership_id INTEGER NOT NULL,
  reward_id INTEGER NOT NULL,
  token_hash TEXT NOT NULL UNIQUE,
  reward_name_snapshot TEXT NOT NULL,
  points_cost_snapshot INTEGER NOT NULL CHECK (points_cost_snapshot > 0),
  created_at TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  consumed_at TEXT,
  FOREIGN KEY (reward_id, cafe_id) REFERENCES rewards(id, cafe_id),
  FOREIGN KEY (membership_id, cafe_id) REFERENCES memberships(id, cafe_id)
);

CREATE TABLE IF NOT EXISTS redemptions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  cafe_id INTEGER NOT NULL REFERENCES cafes(id),
  membership_id INTEGER NOT NULL,
  reward_id INTEGER NOT NULL REFERENCES rewards(id),
  request_id INTEGER NOT NULL UNIQUE REFERENCES redemption_requests(id),
  reward_name_snapshot TEXT NOT NULL,
  points_spent INTEGER NOT NULL CHECK (points_spent > 0),
  confirmed_at TEXT NOT NULL,
  FOREIGN KEY (membership_id, cafe_id) REFERENCES memberships(id, cafe_id)
);
