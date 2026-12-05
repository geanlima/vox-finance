// ignore_for_file: use_build_context_synchronously

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'package:vox_finance/sync/sync.dart';
import 'package:vox_finance/ui/core/service/session_service.dart';
import 'package:vox_finance/ui/pages/auth/login_unificado_page.dart';
import 'package:vox_finance/main_v1.dart' show VoxFinanceApp;

import 'package:vox_finance/ui/core/service/app_version_service.dart';
import 'package:vox_finance/ui/widgets/vox_loading.dart';

/// Ponto único de entrada após login: sempre a app V1 (`lib/ui`, `main_v1.dart`).
class AppGatePage extends StatefulWidget {
  const AppGatePage({super.key});

  @override
  State<AppGatePage> createState() => _AppGatePageState();
}

class _AppGatePageState extends State<AppGatePage> with WidgetsBindingObserver {
  bool _loading = true;
  bool _isLogged = false;

  /// O IndexedDB do Firebase no navegador às vezes responde depois do primeiro
  /// frame. 400 ms tratava isso como "não logado" e abria a tela de login
  /// mesmo com a conta ainda salva.
  Duration get _authWait =>
      kIsWeb ? const Duration(seconds: 8) : const Duration(seconds: 12);

  Duration get _authGrace =>
      kIsWeb ? const Duration(seconds: 5) : const Duration(seconds: 2);

  Future<User?> _getFirebaseUserWithWarmup({
    // No cold start, o primeiro evento de authStateChanges pode ser null antes
    // da persistência nativa terminar de restaurar o usuário — especialmente em
    // aparelhos físicos. Não basta usar .first: isso "congela" como deslogado.
    Duration streamTimeout = const Duration(seconds: 12),
    Duration graceAfterNullEvent = const Duration(seconds: 2),
  }) async {
    final auth = FirebaseAuth.instance;
    if (auth.currentUser != null) return auth.currentUser;

    User? firstEvent;
    try {
      firstEvent = await auth.authStateChanges().first.timeout(streamTimeout);
    } on TimeoutException {
      return auth.currentUser;
    }

    if (firstEvent != null) return firstEvent;

    // firstEvent == null: ainda pode estar restaurando OU sessão inexistente.
    final until = DateTime.now().add(graceAfterNullEvent);
    while (DateTime.now().isBefore(until)) {
      final u = auth.currentUser;
      if (u != null) return u;
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    return auth.currentUser;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isLogged) {
      _sincronizarConta();
    }
  }

  /// Manda o SQLite local conversar com o Postgres do Docker.
  ///
  /// A tela continua lendo o banco local. Esta rodada só existe para o
  /// navegador e o celular ficarem com as mesmas linhas. Sem login do
  /// Firebase não há dono para as linhas, então não há o que sincronizar.
  ///
  /// No celular e no site a sessão gravada entra na hora. O Firebase pode
  /// ainda estar restaurando a conta; a sincronização espera essa conta
  /// em vez de desistir e mandar o usuário de volta ao login.
  void _sincronizarConta() {
    unawaited(_sincronizarQuandoTiverConta());
  }

  Future<void> _sincronizarQuandoTiverConta() async {
    if (!Sync.configurado) return;
    final loginType = await SessionService.instance.getLoginType();
    if (loginType != 'firebase') return;

    final user = FirebaseAuth.instance.currentUser ??
        await _getFirebaseUserWithWarmup(
          streamTimeout: _authWait,
          graceAfterNullEvent: _authGrace,
        );
    if (user == null || !mounted) return;
    await SessionService.instance.saveLogin(
      loginType: 'firebase',
      uid: user.uid,
    );
    await Sync.agora();
  }

  Future<void> _boot() async {
    if (!mounted) return;
    setState(() => _loading = true);

    final logged = await _checkLogged();
    if (logged) {
      // Sempre V1: normaliza prefs antigas (v2 / null).
      await AppVersionService.setSelectedVersion('v1');
    }

    if (!mounted) return;
    setState(() {
      _isLogged = logged;
      _loading = false;
    });
    if (logged) _sincronizarConta();
  }

  Future<bool> _checkLogged() async {
    final logged = await SessionService.instance.isLoggedIn();
    final loginType = await SessionService.instance.getLoginType();

    // Login local segue só por prefs
    if (logged && loginType == 'local') return true;

    // Google já gravado no celular ou no navegador. Entrar na hora.
    // Esperar o Firebase aqui fazia a tela de login aparecer de novo
    // sempre que o app ou o site abria.
    if (logged && loginType == 'firebase') return true;

    // Caso padrão: tenta firebase também (ex.: migração/primeiro uso).
    final fbUser = await _getFirebaseUserWithWarmup(
      streamTimeout: _authWait,
      graceAfterNullEvent: _authGrace,
    );
    if (fbUser != null) {
      await SessionService.instance.saveLogin(
        loginType: 'firebase',
        uid: fbUser.uid,
      );
      return true;
    }

    return false;
  }

  Future<void> _onLoginOk() async {
    await _boot();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      // Esta espera chega a 14s num cold start (12 de timeout do Firebase + 2
      // de carência), e era um spinner mudo.
      return const VoxLoading(mensagem: 'Restaurando sua sessão...');
    }

    if (!_isLogged) {
      return LoginUnificadoPage(onLoginOk: _onLoginOk);
    }

    return const _V1Entry();
  }
}

class _V1Entry extends StatelessWidget {
  const _V1Entry();

  @override
  Widget build(BuildContext context) => const VoxFinanceApp();
}
