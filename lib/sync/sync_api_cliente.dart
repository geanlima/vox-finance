import 'dart:convert';

import 'package:http/http.dart' as http;

import 'sync_contratos.dart';
import 'sync_erros.dart';
import 'sync_identidade.dart';

/// O transporte do sync. Interface para o motor poder ser testado sem rede.
abstract interface class SyncApi {
  /// A lista de tabelas que o servidor aceita.
  Future<List<String>> tabelas();

  Future<EnviarResposta> enviar({
    required String aparelho,
    required List<Mudanca> mudancas,
  });

  Future<ReceberResposta> receber({
    required int cursor,
    required int limite,
    required String aparelho,
  });
}

/// [SyncApi] sobre HTTP.
class SyncApiHttp implements SyncApi {
  /// Raiz da API, por exemplo `http://10.0.2.2:8080` no emulador Android.
  final Uri base;

  final SyncIdentidade identidade;
  final http.Client _cliente;
  final Duration timeout;

  SyncApiHttp({
    required this.base,
    required this.identidade,
    http.Client? cliente,
    this.timeout = const Duration(seconds: 30),
  }) : _cliente = cliente ?? http.Client();

  /// Maior lote que a API aceita num envio.
  ///
  /// Espelha `RepositorioSync.LimiteMaximo`. O motor fatia bem abaixo disso;
  /// a constante esta aqui para o estouro falhar no app, com mensagem clara,
  /// em vez de voltar como 400 do servidor.
  static const int limiteLote = 1000;

  @override
  Future<List<String>> tabelas() async {
    final r = await _chamar('GET', Uri.parse('$base/sync/tabelas'));
    final lista = jsonDecode(r) as List;
    return lista.cast<String>();
  }

  @override
  Future<EnviarResposta> enviar({
    required String aparelho,
    required List<Mudanca> mudancas,
  }) async {
    if (mudancas.length > limiteLote) {
      throw SyncErroHttp(
        0,
        'lote de ${mudancas.length} linhas acima do limite de $limiteLote',
      );
    }

    final r = await _chamar(
      'POST',
      Uri.parse('$base/sync/enviar'),
      corpo: jsonEncode({
        'aparelho': aparelho,
        'mudancas': mudancas.map((m) => m.paraJson()).toList(growable: false),
      }),
    );
    return EnviarResposta.doJson(
      (jsonDecode(r) as Map).cast<String, Object?>(),
    );
  }

  @override
  Future<ReceberResposta> receber({
    required int cursor,
    required int limite,
    required String aparelho,
  }) async {
    final uri = Uri.parse('$base/sync/receber').replace(queryParameters: {
      'cursor': '$cursor',
      'limite': '$limite',
      'aparelho': aparelho,
    });
    final r = await _chamar('GET', uri);
    return ReceberResposta.doJson(
      (jsonDecode(r) as Map).cast<String, Object?>(),
    );
  }

  /// Faz a chamada, e em caso de 401 tenta **uma** vez com token renovado.
  ///
  /// O ID token do Firebase vale uma hora. Num app que fica dias sem abrir, o
  /// primeiro sync depois de voltar cai exatamente nesse 401; sem este retry
  /// o usuario veria "erro de sync" por causa de algo que se resolve sozinho.
  Future<String> _chamar(String metodo, Uri uri, {String? corpo}) async {
    var resposta = await _enviarUma(metodo, uri, corpo, renovarToken: false);

    if (resposta.statusCode == 401) {
      resposta = await _enviarUma(metodo, uri, corpo, renovarToken: true);
      if (resposta.statusCode == 401) {
        throw const SyncSemSessao('a API recusou o token renovado');
      }
    }

    if (resposta.statusCode < 200 || resposta.statusCode >= 300) {
      throw SyncErroHttp(resposta.statusCode, resposta.body);
    }
    return resposta.body;
  }

  Future<http.Response> _enviarUma(
    String metodo,
    Uri uri,
    String? corpo, {
    required bool renovarToken,
  }) async {
    final token = await identidade.token(renovar: renovarToken);
    if (token == null || token.isEmpty) {
      throw const SyncSemSessao('ninguem logado neste aparelho');
    }

    final cabecalhos = {
      'Authorization': 'Bearer $token',
      if (corpo != null) 'Content-Type': 'application/json; charset=utf-8',
    };

    try {
      final pedido = http.Request(metodo, uri)..headers.addAll(cabecalhos);
      if (corpo != null) pedido.body = corpo;

      final fluxo = await _cliente.send(pedido).timeout(timeout);
      return await http.Response.fromStream(fluxo);
    } on SyncErro {
      rethrow;
    } catch (e) {
      // Sem rede, DNS, timeout, servidor fora: tudo cai aqui e tudo significa
      // a mesma coisa para um app offline-first -- tenta no proximo sync.
      throw SyncSemRede('$e');
    }
  }

  void fechar() => _cliente.close();
}
