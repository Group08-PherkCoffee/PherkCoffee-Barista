ALTER TABLE accounts ADD COLUMN password_hash TEXT;

ALTER TABLE cafes ADD COLUMN location TEXT;
ALTER TABLE cafes ADD COLUMN description TEXT;

ALTER TABLE memberships ADD COLUMN public_member_id TEXT;
CREATE UNIQUE INDEX memberships_public_member_id_uq
  ON memberships(public_member_id);

ALTER TABLE redemptions ADD COLUMN cashier_account_id INTEGER REFERENCES accounts(id);

CREATE TABLE IF NOT EXISTS cafe_earning_rules (
  cafe_id INTEGER PRIMARY KEY REFERENCES cafes(id),
  points_per_dollar INTEGER NOT NULL DEFAULT 1 CHECK(points_per_dollar > 0),
  rounding_mode TEXT NOT NULL DEFAULT 'FLOOR'
    CHECK(rounding_mode IN ('FLOOR', 'HALF_UP')),
  updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS purchases (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  cafe_id INTEGER NOT NULL REFERENCES cafes(id),
  membership_id INTEGER NOT NULL,
  cashier_account_id INTEGER NOT NULL REFERENCES accounts(id),
  amount_cents INTEGER NOT NULL CHECK(amount_cents > 0),
  receipt_reference TEXT NOT NULL,
  receipt_normalized TEXT NOT NULL,
  awarded_points INTEGER NOT NULL CHECK(awarded_points >= 0),
  rate_snapshot INTEGER NOT NULL CHECK(rate_snapshot > 0),
  rounding_snapshot TEXT NOT NULL CHECK(rounding_snapshot IN ('FLOOR', 'HALF_UP')),
  created_at TEXT NOT NULL,
  FOREIGN KEY(membership_id, cafe_id) REFERENCES memberships(id, cafe_id),
  UNIQUE(cafe_id, receipt_normalized),
  UNIQUE(id, cafe_id, membership_id)
);

CREATE TABLE IF NOT EXISTS points (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  cafe_id INTEGER NOT NULL,
  membership_id INTEGER NOT NULL,
  type TEXT NOT NULL CHECK(type IN ('earned', 'redeemed')),
  delta INTEGER NOT NULL CHECK(delta <> 0),
  purchase_id INTEGER,
  redemption_id INTEGER,
  description TEXT NOT NULL,
  created_at TEXT NOT NULL,
  FOREIGN KEY(membership_id, cafe_id) REFERENCES memberships(id, cafe_id),
  FOREIGN KEY(purchase_id) REFERENCES purchases(id),
  FOREIGN KEY(redemption_id) REFERENCES redemptions(id),
  CHECK((type = 'earned' AND delta > 0 AND purchase_id IS NOT NULL AND redemption_id IS NULL)
     OR (type = 'redeemed' AND delta < 0 AND redemption_id IS NOT NULL AND purchase_id IS NULL))
);

CREATE UNIQUE INDEX points_purchase_uq ON points(purchase_id) WHERE purchase_id IS NOT NULL;
CREATE UNIQUE INDEX points_redemption_uq ON points(redemption_id) WHERE redemption_id IS NOT NULL;
CREATE INDEX points_membership_activity_idx
  ON points(cafe_id, membership_id, created_at DESC, id DESC);
CREATE INDEX purchases_dashboard_idx ON purchases(cafe_id, created_at);
CREATE INDEX redemptions_dashboard_idx ON redemptions(cafe_id, confirmed_at);
