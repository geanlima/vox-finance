/// Configura o `databaseFactory` do sqflite conforme a plataforma.
///
/// Em mobile/desktop o plugin nativo do sqflite ja registra a factory padrao,
/// entao nao ha nada a fazer. No navegador nao existe plugin nativo: o banco
/// roda como SQLite compilado em WASM sobre IndexedDB.
library;

export 'db_factory_io.dart'
    if (dart.library.js_interop) 'db_factory_web.dart';
