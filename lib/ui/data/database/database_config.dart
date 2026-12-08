// lib/ui/data/database/database_config.dart
// ignore_for_file: depend_on_referenced_packages

import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class DatabaseConfig {
  /// Nome do arquivo do banco
  static const String dbName = 'vox_finance.db';

  /// Versão atual do schema
  static const int dbVersion = 70;

  /// Retorna o caminho completo do arquivo do banco
  static Future<String> getDatabasePath() async {
    // No navegador nao existe sistema de arquivos nem path_provider: o nome do
    // arquivo e usado como chave do banco no IndexedDB.
    if (kIsWeb) return dbName;

    final Directory dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, dbName);
  }
}
