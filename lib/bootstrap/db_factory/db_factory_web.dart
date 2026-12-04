import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// Web: SQLite compilado em WASM, persistido em IndexedDB.
///
/// Usa a variante sem web worker (banco na thread principal). Ela precisa
/// apenas de `web/sqlite3.wasm`, enquanto a variante com worker exigiria
/// tambem `web/sqflite_sw.js` — gerado por
/// `dart run sqflite_common_ffi_web:setup`, que hoje falha neste ambiente
/// (o webdev do script procura `.\bin\dart`, caminho inexistente no Windows).
Future<void> configurarDatabaseFactory() async {
  databaseFactory = databaseFactoryFfiWebNoWebWorker;
}
