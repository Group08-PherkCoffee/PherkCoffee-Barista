import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

const demoManagerToken = 'demo-manager-session';
const demoCashierToken = 'demo-cashier-session';
const demoCustomerToken = 'demo-customer-session';
const demoOtherManagerToken = 'demo-other-manager-session';
const demoPassword = 'Coffee123!';

String hashSecret(String value) =>
    sha256.convert(utf8.encode(value)).toString();

String randomHex(int bytes) {
  final random = Random.secure();
  return List.generate(
    bytes,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

String hashPassword(String password, {String? salt, int iterations = 60000}) {
  final actualSalt = salt ?? randomHex(16);
  final key = _pbkdf2(password, actualSalt, iterations);
  return 'pbkdf2-sha256\$$iterations\$$actualSalt\$$key';
}

bool verifyPassword(String password, String encoded) {
  final parts = encoded.split(r'$');
  if (parts.length != 4 || parts[0] != 'pbkdf2-sha256') return false;
  final iterations = int.tryParse(parts[1]);
  if (iterations == null || iterations < 10000) return false;
  final calculated = hashPassword(
    password,
    salt: parts[2],
    iterations: iterations,
  );
  var different = calculated.length ^ encoded.length;
  for (var i = 0; i < min(calculated.length, encoded.length); i++) {
    different |= calculated.codeUnitAt(i) ^ encoded.codeUnitAt(i);
  }
  return different == 0;
}

String _pbkdf2(String password, String saltHex, int iterations) {
  final salt = Uint8List.fromList([
    for (var i = 0; i < saltHex.length; i += 2)
      int.parse(saltHex.substring(i, i + 2), radix: 16),
  ]);
  final input = Uint8List(salt.length + 4)
    ..setAll(0, salt)
    ..setAll(salt.length, const [0, 0, 0, 1]);
  final hmac = Hmac(sha256, utf8.encode(password));
  var u = Uint8List.fromList(hmac.convert(input).bytes);
  final output = Uint8List.fromList(u);
  for (var round = 1; round < iterations; round++) {
    u = Uint8List.fromList(hmac.convert(u).bytes);
    for (var i = 0; i < output.length; i++) {
      output[i] ^= u[i];
    }
  }
  return output.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}

class LoyaltyDatabase {
  LoyaltyDatabase._(this.db);
  final Database db;

  factory LoyaltyDatabase.memory() {
    final database = sqlite3.openInMemory();
    database.execute('PRAGMA foreign_keys = ON');
    database.execute('PRAGMA busy_timeout = 5000');
    return LoyaltyDatabase._(database);
  }

  factory LoyaltyDatabase.file(String path) {
    Directory(p.dirname(p.absolute(path))).createSync(recursive: true);
    final database = sqlite3.open(path);
    database.execute('PRAGMA foreign_keys = ON');
    database.execute('PRAGMA journal_mode = WAL');
    database.execute('PRAGMA busy_timeout = 5000');
    return LoyaltyDatabase._(database);
  }

  void migrate({String migrationsDirectory = 'migrations'}) {
    db.execute(
      'CREATE TABLE IF NOT EXISTS schema_migrations (version INTEGER PRIMARY KEY, applied_at TEXT NOT NULL)',
    );
    final directory = Directory(migrationsDirectory);
    if (!directory.existsSync()) {
      throw StateError('Migration directory not found: $migrationsDirectory');
    }
    final files =
        directory
            .listSync()
            .whereType<File>()
            .where((file) => p.extension(file.path) == '.sql')
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final name = p.basename(file.path);
      final version = int.tryParse(name.split('_').first);
      if (version == null) {
        throw StateError('Migration filename must start with a number: $name');
      }
      if (db.select('SELECT 1 FROM schema_migrations WHERE version = ?', [
        version,
      ]).isNotEmpty) {
        continue;
      }
      db.execute('BEGIN IMMEDIATE');
      try {
        db.execute(file.readAsStringSync());
        db.execute(
          'INSERT INTO schema_migrations(version, applied_at) VALUES (?, ?)',
          [version, DateTime.now().toUtc().toIso8601String()],
        );
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    }
  }

  /// Repeatable review fixtures. Rerunning never adds transactional rows or
  /// changes existing balances.
  void seedDemo() {
    final now = DateTime.now().toUtc().toIso8601String();
    final expiry = DateTime.now()
        .toUtc()
        .add(const Duration(days: 30))
        .toIso8601String();
    final passwordHash = hashPassword(demoPassword, iterations: 10000);
    db.execute('BEGIN IMMEDIATE');
    try {
      const cafes = [
        (
          1,
          'Bloom & Bean',
          'BKK1, Phnom Penh',
          'Neighborhood coffee and easy rewards.',
        ),
        (
          2,
          'Riverstone Cafe',
          'Riverside, Phnom Penh',
          'Slow mornings beside the river.',
        ),
        (
          3,
          'Sunday Roast',
          'Toul Tom Poung, Phnom Penh',
          'Good cold brew and warm company.',
        ),
      ];
      for (final cafe in cafes) {
        db.execute(
          '''INSERT INTO cafes(id, name, location, description) VALUES (?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET name=excluded.name, location=excluded.location, description=excluded.description''',
          [cafe.$1, cafe.$2, cafe.$3, cafe.$4],
        );
      }
      const accounts = [
        (1, 'owner@demo.test', 'Demo Manager'),
        (2, 'cashier@demo.test', 'Demo Cashier'),
        (3, 'customer@demo.test', 'Demo Customer'),
        (4, 'other-owner@demo.test', 'Riverstone Manager'),
        (5, 'newcustomer@demo.test', 'New Customer'),
      ];
      for (final account in accounts) {
        db.execute(
          '''INSERT INTO accounts(id, email, display_name, password_hash) VALUES (?, ?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET email=excluded.email, display_name=excluded.display_name,
          password_hash=COALESCE(accounts.password_hash, excluded.password_hash)''',
          [account.$1, account.$2, account.$3, passwordHash],
        );
      }
      db.execute(
        "INSERT OR IGNORE INTO staff(cafe_id, account_id, role) VALUES (1, 1, 'manager')",
      );
      db.execute(
        "INSERT OR IGNORE INTO staff(cafe_id, account_id, role) VALUES (1, 2, 'staff')",
      );
      db.execute(
        "INSERT OR IGNORE INTO staff(cafe_id, account_id, role) VALUES (2, 4, 'manager')",
      );
      db.execute(
        "INSERT OR IGNORE INTO memberships(id, cafe_id, account_id, points_balance, public_member_id) VALUES (1, 1, 3, 0, 'M1028')",
      );
      db.execute(
        "INSERT OR IGNORE INTO memberships(id, cafe_id, account_id, points_balance, public_member_id) VALUES (2, 2, 3, 10, 'M2042')",
      );
      for (final entry in <(String, int)>[
        (demoManagerToken, 1),
        (demoCashierToken, 2),
        (demoCustomerToken, 3),
        (demoOtherManagerToken, 4),
      ]) {
        db.execute(
          'INSERT OR REPLACE INTO sessions(token_hash, account_id, expires_at) VALUES (?, ?, ?)',
          [hashSecret(entry.$1), entry.$2, expiry],
        );
      }
      for (final rule in const [
        (1, 1, 'FLOOR'),
        (2, 2, 'HALF_UP'),
        (3, 1, 'FLOOR'),
      ]) {
        db.execute(
          '''INSERT INTO cafe_earning_rules(cafe_id, points_per_dollar, rounding_mode, updated_at)
          VALUES (?, ?, ?, ?) ON CONFLICT(cafe_id) DO NOTHING''',
          [rule.$1, rule.$2, rule.$3, now],
        );
      }
      const rewards = [
        (1, 1, 'Free iced latte', 'Any regular iced latte', 20, 1),
        (2, 1, r'$2 off your order', 'Discount on one order', 50, 1),
        (3, 1, 'Free cookie', 'One house cookie', 12, 0),
        (4, 2, 'River cold brew', 'One regular cold brew', 25, 1),
        (5, 3, 'Sunday espresso', 'One espresso', 15, 1),
      ];
      for (final reward in rewards) {
        db.execute(
          '''INSERT INTO rewards(id, cafe_id, name, description, points_cost, is_active, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO NOTHING''',
          [
            reward.$1,
            reward.$2,
            reward.$3,
            reward.$4,
            reward.$5,
            reward.$6,
            now,
            now,
          ],
        );
      }
      db.execute(
        '''INSERT OR IGNORE INTO purchases(id, cafe_id, membership_id, cashier_account_id,
          amount_cents, receipt_reference, receipt_normalized, awarded_points, rate_snapshot,
          rounding_snapshot, created_at) VALUES (900, 2, 2, 4, 500, 'SEED-RIVER-001',
          'SEED-RIVER-001', 10, 2, 'HALF_UP', ?)''',
        [now],
      );
      db.execute(
        '''INSERT OR IGNORE INTO points(id, cafe_id, membership_id, type, delta, purchase_id,
          description, created_at) VALUES (900, 2, 2, 'earned', 10, 900,
          'Counter purchase', ?)''',
        [now],
      );
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void dispose() => db.dispose();
}
