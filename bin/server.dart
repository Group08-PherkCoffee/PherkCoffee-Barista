import 'dart:io';

import 'package:pherkcoffee/backend/api.dart';
import 'package:pherkcoffee/backend/database.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

Future<void> main(List<String> arguments) async {
  final dbPath = Platform.environment['PHERK_DB_PATH'] ?? '.dart_tool/pherkcoffee.sqlite3';
  final host = Platform.environment['PHERK_API_HOST'] ?? '127.0.0.1';
  final port = int.tryParse(Platform.environment['PHERK_API_PORT'] ?? '') ?? 8080;
  final database = LoyaltyDatabase.file(dbPath)..migrate();
  if (arguments.contains('--seed-demo')) database.seedDemo();

  final server = await shelf_io.serve(LoyaltyApi(database).handler, host, port);
  stdout.writeln('PherkCoffee API listening on http://${server.address.host}:${server.port}');
  if (arguments.contains('--seed-demo')) {
    stdout.writeln('Demo fixtures enabled. See README for local-only session tokens.');
  }

  ProcessSignal.sigint.watch().listen((_) async {
    await server.close(force: true);
    database.dispose();
    exit(0);
  });
}
