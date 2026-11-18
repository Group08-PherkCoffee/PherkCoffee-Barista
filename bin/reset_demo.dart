import 'dart:io';

import 'package:path/path.dart' as p;

void main(List<String> arguments) {
  final path =
      Platform.environment['PHERK_DB_PATH'] ?? '.dart_tool/pherkcoffee.sqlite3';
  final resolved = p.normalize(p.absolute(path));
  final allowedRoot = p.normalize(p.absolute('.dart_tool'));
  if (!p.isWithin(allowedRoot, resolved) || !arguments.contains('--confirm')) {
    stderr.writeln(
      'Refusing to reset. The database must be inside .dart_tool and --confirm is required.',
    );
    exitCode = 2;
    return;
  }
  final file = File(resolved);
  if (file.existsSync()) file.deleteSync();
  for (final suffix in const ['-wal', '-shm']) {
    final sidecar = File('$resolved$suffix');
    if (sidecar.existsSync()) sidecar.deleteSync();
  }
  stdout.writeln('Removed disposable demo database: $resolved');
  stdout.writeln('Run: dart run bin/server.dart --seed-demo');
}
