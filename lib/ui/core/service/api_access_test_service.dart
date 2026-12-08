import 'package:http/http.dart' as http;

/// Resultado do teste de conectividade com a URL base da API.
class ApiAccessTestResult {
  ApiAccessTestResult({
    required this.sucesso,
    required this.mensagem,
    this.statusCode,
    this.urlTestada,
    this.healthStatusCode,
    this.healthUrlTestada,
  });

  final bool sucesso;
  final String mensagem;
  final int? statusCode;
  final String? urlTestada;
  final int? healthStatusCode;
  final String? healthUrlTestada;
}

/// Teste: GET em `/api/health` (URL derivada da base configurada).
class ApiAccessTestService {
  ApiAccessTestService._();
  static final ApiAccessTestService instance = ApiAccessTestService._();

  static const _timeout = Duration(seconds: 15);

  /// Monta `.../api/health` sem gerar `.../api/api/health` quando a base já é `.../api`.
  static Uri healthUriFromBaseInput(String trimmed) {
    final u = Uri.parse(trimmed.replaceAll(RegExp(r'/+$'), ''));
    final p = u.path;
    if (p.isEmpty || p == '/') {
      return u.replace(path: '/api/health');
    }
    if (p == '/api' || p.endsWith('/api')) {
      return u.replace(path: '/api/health');
    }
    return Uri.parse('${u.origin}/api/health');
  }

  /// GET em `{base}/saude`, sem seguir redirecionamento.
  ///
  /// Um 308 (http → https) precisa aparecer: o sync não segue esse salto
  /// num POST, então um teste que “desse certo” esconderia a falha real.
  Future<ApiAccessTestResult> testarSaude(String rawUrl) async {
    final trimmed = rawUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) {
      return ApiAccessTestResult(
        sucesso: false,
        mensagem: 'Informe a URL da sincronização.',
      );
    }
    final base = Uri.tryParse(trimmed);
    if (base == null ||
        !base.hasScheme ||
        (base.scheme != 'http' && base.scheme != 'https')) {
      return ApiAccessTestResult(
        sucesso: false,
        mensagem: 'URL inválida. Use http ou https, sem barra no final.',
      );
    }

    final saude = Uri.parse('$trimmed/saude');
    final cliente = http.Client();
    try {
      final pedido = http.Request('GET', saude)..followRedirects = false;
      final fluxo = await cliente.send(pedido).timeout(_timeout);
      final resposta = await http.Response.fromStream(fluxo);
      final codigo = resposta.statusCode;
      if (codigo >= 300 && codigo < 400) {
        final destino = resposta.headers['location'] ?? '';
        return ApiAccessTestResult(
          sucesso: false,
          statusCode: codigo,
          urlTestada: saude.toString(),
          mensagem:
              'O servidor redirecionou (HTTP $codigo)'
              '${destino.isEmpty ? '' : ' para $destino'}. '
              'Use o endereço final, em https, sem barra no fim.',
        );
      }
      final ok = codigo >= 200 && codigo < 300;
      return ApiAccessTestResult(
        sucesso: ok,
        statusCode: codigo,
        urlTestada: saude.toString(),
        mensagem: ok
            ? 'Conexão ok.\nGET $saude\nHTTP $codigo'
            : 'A API respondeu HTTP $codigo em $saude',
      );
    } catch (e) {
      return ApiAccessTestResult(
        sucesso: false,
        urlTestada: saude.toString(),
        mensagem: 'Não foi possível conectar em $saude.\n$e',
      );
    } finally {
      cliente.close();
    }
  }

  Future<ApiAccessTestResult> testarUrlBase(String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return ApiAccessTestResult(
        sucesso: false,
        mensagem: 'Informe a URL em Parâmetros.',
      );
    }
    final base = Uri.tryParse(trimmed);
    if (base == null ||
        !base.hasScheme ||
        (base.scheme != 'http' && base.scheme != 'https')) {
      return ApiAccessTestResult(
        sucesso: false,
        mensagem: 'URL inválida. Use http ou https.',
      );
    }

    final semBarraFinal = trimmed.replaceAll(RegExp(r'/+$'), '');
    final healthUri = healthUriFromBaseInput(trimmed);

    int? healthCode;
    Object? healthErro;

    try {
      final r = await http.get(healthUri).timeout(_timeout);
      healthCode = r.statusCode;
    } catch (e) {
      healthErro = e;
    }

    final healthOk =
        healthCode != null && healthCode >= 200 && healthCode < 300;

    final buf = StringBuffer();
    buf.writeln('Health (GET): ${healthUri.toString()}');
    if (healthCode != null) {
      buf.writeln('Status: HTTP $healthCode');
    } else {
      buf.writeln('Falha: ${healthErro ?? 'erro'}');
    }

    return ApiAccessTestResult(
      sucesso: healthOk,
      statusCode: null,
      urlTestada: semBarraFinal,
      healthStatusCode: healthCode,
      healthUrlTestada: healthUri.toString(),
      mensagem: buf.toString().trim(),
    );
  }
}
