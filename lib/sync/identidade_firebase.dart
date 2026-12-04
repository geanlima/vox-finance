import 'package:firebase_auth/firebase_auth.dart';

import 'sync_identidade.dart';

/// [SyncIdentidade] apoiada no Firebase Auth, que e o login que o app ja usa
/// (e-mail/senha e Google).
///
/// E o unico arquivo do pacote `lib/sync` que importa Firebase. A API valida
/// este ID token contra as chaves publicas do Google; nao existe chave de
/// service account no servidor, e o Firebase nao guarda dado nenhum do app.
class IdentidadeFirebase implements SyncIdentidade {
  final FirebaseAuth _auth;

  IdentidadeFirebase({FirebaseAuth? auth})
      : _auth = auth ?? FirebaseAuth.instance;

  @override
  Future<String?> uid() async => _auth.currentUser?.uid;

  @override
  Future<String?> token({bool renovar = false}) async {
    final usuario = _auth.currentUser;
    if (usuario == null) return null;
    // O SDK renova sozinho quando o token esta perto de expirar; `renovar`
    // existe para o caso em que a API ja recusou o que tinhamos em maos.
    return usuario.getIdToken(renovar);
  }
}
