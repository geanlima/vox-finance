import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:google_identity_services_web/id.dart' as gis;
import 'package:google_identity_services_web/loader.dart';
import 'package:web/web.dart' as web;

/// Um único `initialize` para a página. O token volta nesta mesma origem,
/// sem abrir `firebaseapp.com/__/auth/handler`.
class GoogleWebAuth {
  GoogleWebAuth._();

  static const clientId =
      '202142787204-ncee5bav9ain0vsn43fcfh65vmm21gbq.apps.googleusercontent.com';

  static final _tokens = StreamController<String>.broadcast();
  static final _messages = StreamController<String>.broadcast();

  static Stream<String> get idTokens => _tokens.stream;
  static Stream<String> get messages => _messages.stream;

  /// Abre o seletor do Google a partir do clique no botão do app.
  /// Precisa ser síncrono: se esperar um Future, o Chrome recusa o pedido.
  static void prompt() {
    if (_init == null) {
      _messages.add('O Google ainda está carregando. Clique de novo.');
      ensureInit();
      return;
    }
    gis.id.prompt((gis.PromptMomentNotification moment) {
      if (moment.isDismissedMoment()) {
        if (moment.getDismissedReason() ==
            gis.MomentDismissedReason.credential_returned) {
          return;
        }
        _messages.add('Login com Google cancelado.');
        return;
      }
      if (moment.isNotDisplayed() || moment.isSkippedMoment()) {
        final reason = moment.getNotDisplayedReason()?.toString() ??
            moment.getSkippedReason()?.toString() ??
            'indisponível';
        _messages.add(
          'O Chrome não abriu a conta ($reason). '
          'Clique em Continuar como Gean.',
        );
      }
    });
  }

  static Future<void>? _init;

  static Future<void> ensureInit() {
    return _init ??= _doInit();
  }

  static bool _gisAlreadyLoaded() {
    final google = web.window.getProperty<JSObject?>('google'.toJS);
    if (google == null) return false;
    final accounts = google.getProperty<JSObject?>('accounts'.toJS);
    if (accounts == null) return false;
    return accounts.getProperty<JSAny?>('id'.toJS) != null;
  }

  static Future<void> _doInit() async {
    if (!_gisAlreadyLoaded()) {
      await loadWebSdk();
    }
    gis.id.initialize(
      gis.IdConfiguration(
        client_id: clientId,
        auto_select: false,
        cancel_on_tap_outside: true,
        itp_support: true,
        use_fedcm_for_prompt: true,
        callback: (gis.CredentialResponse response) {
          final token = response.credential;
          if (token != null && token.isNotEmpty) {
            _tokens.add(token);
            return;
          }
          final detail = response.error_detail ?? response.error;
          _tokens.addError(
            detail ?? 'O Google não devolveu o token de identidade.',
          );
        },
      ),
    );
    _registerView();
  }
}

const _viewType = 'vox-google-signin';
bool _viewRegistered = false;

void _registerView() {
  if (_viewRegistered) return;
  _viewRegistered = true;
  ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
    final div = web.HTMLDivElement()
      ..style.width = '100%'
      ..style.height = '44px';
    Future<void>.delayed(const Duration(milliseconds: 40), () {
      final raw = div.clientWidth;
      final width = (raw >= 200 ? raw : 320).toDouble().clamp(200, 400).toDouble();
      gis.id.renderButton(
        div,
        gis.GsiButtonConfiguration(
          type: gis.ButtonType.standard,
          theme: gis.ButtonTheme.outline,
          size: gis.ButtonSize.large,
          text: gis.ButtonText.continue_with,
          shape: gis.ButtonShape.rectangular,
          logo_alignment: gis.ButtonLogoAlignment.left,
          width: width,
          locale: 'pt-BR',
        ),
      );
    });
    return div;
  });
}

Widget buildGoogleWebButton() {
  return FutureBuilder<void>(
    future: GoogleWebAuth.ensureInit(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Text(
          'Google indisponível: ${snapshot.error}',
          textAlign: TextAlign.center,
        );
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const SizedBox(
          height: 44,
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        );
      }
      return const SizedBox(
        height: 44,
        width: double.infinity,
        child: HtmlElementView(viewType: _viewType),
      );
    },
  );
}
