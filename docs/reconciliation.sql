-- Every cached balance must equal its signed ledger total.
SELECT m.cafe_id, m.id AS membership_id, m.points_balance,
       COALESCE(SUM(p.delta), 0) AS ledger_balance
FROM memberships m
LEFT JOIN points p ON p.cafe_id = m.cafe_id AND p.membership_id = m.id
GROUP BY m.cafe_id, m.id, m.points_balance
HAVING m.points_balance <> COALESCE(SUM(p.delta), 0);

-- Both queries must return no rows.
SELECT purchase_id, COUNT(*) AS entries
FROM points WHERE purchase_id IS NOT NULL GROUP BY purchase_id HAVING COUNT(*) > 1;
SELECT redemption_id, COUNT(*) AS entries
FROM points WHERE redemption_id IS NOT NULL GROUP BY redemption_id HAVING COUNT(*) > 1;
