import 'dart:io';
import 'package:hedrion_api/hedrion_api.dart';

Future<void> main() async {
  final url = Platform.environment['DATABASE_URL'];
  if (url == null) {
    stderr.writeln('Set DATABASE_URL.');
    exitCode = 64;
    return;
  }
  final db = Database.connect(url);
  try {
    await migrateDatabase(
        db,
        File(Platform.environment['MIGRATION_FILE'] ??
            '../../infrastructure/migrations/001_initial.sql'));
    stdout.writeln('Migrations applied.');
  } finally {
    await db.close();
  }
}
