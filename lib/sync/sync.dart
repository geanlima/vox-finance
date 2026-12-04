import 'package:sqflite/sqflite.dart';

import '../ui/data/database/database_initializer.dart';
import 'identidade_firebase.dart';
import 'sync_api_cliente.dart';
import 'sync_erros.dart';
import 'sync_motor.dart';

export 'sync_contratos.dart';
export 'sync_erros.dart';
export 'sync_motor.dart' show ResultadoSync, SyncMotor;

/// Ponto de entrada do sync para o resto do app.
///
/// Existe para que uma tela precise saber uma linha so -- `await Sync.agora()`
/// -- e nao a montagem de banco, identidade e transporte.
///
/// **Nasce desligado.** Sem `VOX_SYNC_API` o app se comporta exatamente como
/// antes: banco local, zero rede. Ligar e uma decisao de build, nao um default
/// que vaza para producao sem ninguem ter escolhido o servidor.
abstract final class Sync {
  /// Raiz da API, vinda do build:
  ///
  /// ```
  /// flutter run --dart-define=VOX_SYNC_API=http://10.0.2.2:8080
  /// ```
  ///
  /// `10.0.2.2` e como o emulador Android alcanca o `localhost` da maquina;
  /// no iOS Simulator e `localhost` mesmo, e em aparelho fisico e o IP da
  /// maquina na rede local.
  static const String urlApi = String.fromEnvironment(
    'VOX_SYNC_API',
    defaultValue: '',
  );

  /// `false` quando o build nao aponta para servidor nenhum.
  static bool get configurado => urlApi.isNotEmpty;

  static SyncMotor? _motor;
  static SyncApiHttp? _transporte;

  /// O motor, montado uma vez.
  ///
  /// `openDatabase` do sqflite e single instance, entao pedir o banco aqui
  /// devolve a mesma conexao que os repositorios do app usam -- o que importa:
  /// a guarda dos gatilhos e por banco, e duas conexoes a veriam em momentos
  /// diferentes.
  static Future<SyncMotor?> motor() async {
    if (!configurado) return null;
    if (_motor != null) return _motor;

    final Database db = await DatabaseInitializer.initialize();
    final transporte = SyncApiHttp(
      base: Uri.parse(urlApi),
      identidade: IdentidadeFirebase(),
    );

    _transporte = transporte;
    return _motor = SyncMotor(db: db, api: transporte, identidade: transporte.identidade);
  }

  /// Roda uma rodada agora. Nunca estoura: devolve o erro no resultado.
  ///
  /// Chamar isto quando o app volta do background e depois de o usuario
  /// gravar algo e suficiente para um app de financas pessoais; nao ha motivo
  /// para um timer periodico gastando bateria.
  static Future<ResultadoSync> agora() async {
    final m = await motor();
    if (m == null) {
      return const ResultadoSync(
        erro: SyncSemSessao('sync nao configurado neste build'),
      );
    }
    return m.sincronizar();
  }

  /// Solta o cliente HTTP. Para teste e para logout.
  static void descartar() {
    _transporte?.fechar();
    _transporte = null;
    _motor = null;
  }
}
