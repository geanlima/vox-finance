import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../firebase_options.dart';

class FirebaseBootstrap {
  FirebaseBootstrap._();

  static Future<void> ensureInitialized() async {
    WidgetsFlutterBinding.ensureInitialized();

    // ✅ se já existe, não inicializa de novo
    if (Firebase.apps.isEmpty) {
      try {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      } on FirebaseException catch (e) {
        // ✅ hot restart / estado estranho: se for duplicate-app, ignora
        if (e.code != 'duplicate-app') rethrow;
      }
    }

    // Sem isto o navegador esquece o Google ao fechar a aba. LOCAL grava a
    // sessão no IndexedDB e a próxima abertura entra direto.
    if (kIsWeb) {
      await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
    }
  }
}
