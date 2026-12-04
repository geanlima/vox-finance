// lib/ui/data/migrations/migration_factory.dart

import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/ui/data/migrations/migrations_v1.dart';

// os nomes abaixo DEVEM bater com os arquivos de verdade
import 'migrations_v2_v15.dart';
import 'migration_v63_sync.dart';
import 'migration_v64_fila_entrada.dart';

class MigrationFactory {
  /// Criação inicial (versão 1) – cria todas as tabelas base
  /// e já aplica migrações até a versão alvo.
  static Future<void> create(Database db, int targetVersion) async {
    // cria estrutura base (v1)
    await MigrationV1.create(db);

    // aplica todas as migrações de 2 até targetVersion (hoje 22)
    await MigrationV2toV15.upgrade(db, 1, targetVersion);

    // colunas de identidade/versionamento usadas pelo sync
    if (targetVersion >= MigrationV63Sync.versao) {
      await MigrationV63Sync.aplicar(db);
    }

    // fila de entrada do sync
    if (targetVersion >= MigrationV64FilaEntrada.versao) {
      await MigrationV64FilaEntrada.aplicar(db);
    }
  }

  /// Upgrades do banco – da versão [oldVersion] até [newVersion]
  static Future<void> upgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    await MigrationV2toV15.upgrade(db, oldVersion, newVersion);

    if (oldVersion < MigrationV63Sync.versao &&
        newVersion >= MigrationV63Sync.versao) {
      await MigrationV63Sync.aplicar(db);
    }

    if (oldVersion < MigrationV64FilaEntrada.versao &&
        newVersion >= MigrationV64FilaEntrada.versao) {
      await MigrationV64FilaEntrada.aplicar(db);
    }
  }

  /// Ajustes pós-abertura (garante tabelas/colunas core)
  static Future<void> ensureIntegrity(Database db) async {
    await MigrationV2toV15.ensureTables(db);
  }
}
