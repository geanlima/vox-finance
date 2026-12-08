import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

class FirebaseAuthService {
  FirebaseAuthService._();
  static final instance = FirebaseAuthService._();

  final _auth = FirebaseAuth.instance;

  /// Cliente OAuth web do projeto `aplicativo-vox-finance`.
  static const webClientId =
      '202142787204-ncee5bav9ain0vsn43fcfh65vmm21gbq.apps.googleusercontent.com';

  GoogleSignIn? _webSignIn;

  /// Instância usada pelo botão do Google na web. Criar isto chama `init`
  /// com o client id, que o botão precisa antes de aparecer.
  GoogleSignIn get webGoogleSignIn {
    return _webSignIn ??= GoogleSignIn(
      clientId: webClientId,
      scopes: const ['email', 'profile'],
    );
  }

  /// Token JWT do botão do Google na web. Não abre o handler do Firebase.
  Future<User?> signInWithGoogleIdToken(String idToken) async {
    final credential = GoogleAuthProvider.credential(idToken: idToken);
    final userCred = await _auth.signInWithCredential(credential);
    return userCred.user;
  }

  Future<User?> signInWithGoogleAccount(GoogleSignInAccount account) async {
    final googleAuth = await account.authentication;
    if (googleAuth.idToken == null) {
      throw FirebaseAuthException(
        code: 'missing-id-token',
        message: 'O Google não devolveu o token de identidade.',
      );
    }
    final credential = GoogleAuthProvider.credential(
      idToken: googleAuth.idToken,
      accessToken: googleAuth.accessToken,
    );
    final userCred = await _auth.signInWithCredential(credential);
    return userCred.user;
  }

  Future<User?> signInWithGoogle({bool forceAccountPicker = true}) async {
    if (kIsWeb) {
      return _signInWithGoogleWeb(forceAccountPicker: forceAccountPicker);
    }

    final googleSignIn = GoogleSignIn(scopes: ['email', 'profile']);

    if (forceAccountPicker) {
      await googleSignIn.signOut();
    }

    final googleUser = await googleSignIn.signIn();
    if (googleUser == null) return null;

    final googleAuth = await googleUser.authentication;

    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    final userCred = await _auth.signInWithCredential(credential);
    return userCred.user;
  }

  /// Popup do Firebase. O redirect perde a sessão na volta ao localhost, e o
  /// botão do Identity Services abre `accounts.google.com/gsi/transform` em
  /// branco. O popup devolve a conta para esta mesma página.
  Future<User?> _signInWithGoogleWeb({required bool forceAccountPicker}) async {
    final provider = GoogleAuthProvider()
      ..addScope('email')
      ..addScope('profile');
    if (forceAccountPicker) {
      provider.setCustomParameters({'prompt': 'select_account'});
    }
    try {
      final cred = await _auth.signInWithPopup(provider);
      return cred.user;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' ||
          e.code == 'cancelled-popup-request') {
        return null;
      }
      rethrow;
    }
  }

  Future<void> signOut() async {
    await _auth.signOut();
    if (!kIsWeb) {
      await GoogleSignIn().signOut();
    }
  }
}