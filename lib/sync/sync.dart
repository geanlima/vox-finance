import 'dart:async';

import 'package:sqflite/sqflite.dart';

import '../ui/data/service/db_service.dart';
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
  /// Endereço que entrou no build, via `--dart-define=VOX_SYNC_API`.
  ///
  /// Parâmetros pode substituir este valor. Sem os dois, o sync fica desligado.
  static const String urlCompilada = String.fromEnvironment(
    'VOX_SYNC_API',
    defaultValue: '',
  );

  /// Raiz da API em uso agora, sem barra no fim.
  ///
  /// Começa em [urlCompilada]. [usarUrl] troca quando o usuário salva outra
  /// em Parâmetros, e a próxima rodada já fala com o endereço novo.
  static String urlApi = urlCompilada;

  /// `false` quando nem o build nem Parâmetros apontam para um servidor.
  static bool get configurado => urlApi.isNotEmpty;

  static final List<void Function(ResultadoSync)> _ouvintes = [];

  /// Avisa quem está na tela quando uma rodada termina.
  ///
  /// A Home e os Cartões leem o SQLite uma vez, ao abrir. Sem este aviso, o
  /// sync grava os cartões do celular e a página continua vazia.
  static void ouvir(void Function(ResultadoSync) ouvinte) {
    _ouvintes.add(ouvinte);
  }

  static void esquecer(void Function(ResultadoSync) ouvinte) {
    _ouvintes.remove(ouvinte);
  }

  /// O que a ultima rodada devolveu. `null` antes da primeira.
  static ResultadoSync? ultimo;

  static bool _falhaPendente = false;

  /// Devolve, uma vez so, a falha que ninguem mostrou ao usuario ainda.
  ///
  /// A rodada do boot acaba antes da V1 montar, entao o `ouvir` dela nao
  /// estava registrado para receber a falha. Sem isto, um sync que morreu em
  /// 401 ou em "dono diferente" nao deixa rastro: o usuario so ve que o
  /// lancamento do outro aparelho nao chegou.
  static SyncErro? consumirFalhaPendente() {
    if (!_falhaPendente) return null;
    _falhaPendente = false;
    return ultimo?.erro;
  }

  static Timer? _agendado;
  static bool _emRodada = false;
  static bool _pedidoDuranteRodada = false;

  /// Espera entre a ultima gravacao e a rodada agendada.
  ///
  /// Salvar um lancamento parcelado grava dezenas de linhas em sequencia; sem
  /// a espera, cada uma pediria uma rodada propria.
  static Duration esperaDoAgendamento = const Duration(seconds: 3);

  /// Pede uma rodada "em instantes", juntando as gravacoes proximas numa so.
  ///
  /// E o que os repositorios chamam depois de gravar. Sem isto, uma linha
  /// criada aqui so subia na proxima abertura do app -- e era por isso que o
  /// lancamento feito no navegador nao aparecia no celular.
  static void agendar() {
    if (!configurado) return;
    _agendado?.cancel();
    _agendado = Timer(esperaDoAgendamento, _dispararAgendado);
  }

  /// Cancela a rodada agendada, se houver. Para logout e para teste.
  static void cancelarAgendamento() {
    _agendado?.cancel();
    _agendado = null;
  }

  static void _dispararAgendado() {
    _agendado = null;
    // Uma rodada em andamento ja vai subir o que acabou de ser gravado; se
    // ela passou da fase de envio, o pedido volta na saida dela.
    if (_emRodada) {
      _pedidoDuranteRodada = true;
      return;
    }
    unawaited(agora());
  }

  /// Passa a usar [url]. Vazio desliga o sync. Descarta o cliente antigo.
  static void usarUrl(String url) {
    final n = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (n == urlApi) return;
    urlApi = n;
    descartar();
  }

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

    final Database db = await DbService().db;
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
        erro: SyncSemSessao(
          'Informe a URL de sincronização em Parâmetros.',
        ),
      );
    }
    _emRodada = true;
    final ResultadoSync r;
    try {
      r = await m.sincronizar();
    } finally {
      _emRodada = false;
    }

    ultimo = r;
    if (!r.ok) _falhaPendente = true;

    for (final ouvinte in List<void Function(ResultadoSync)>.of(_ouvintes)) {
      ouvinte(r);
    }

    if (_pedidoDuranteRodada) {
      _pedidoDuranteRodada = false;
      agendar();
    }
    return r;
  }

  /// Solta o cliente HTTP. Para teste e para logout.
  static void descartar() {
    cancelarAgendamento();
    _transporte?.fechar();
    _transporte = null;
    _motor = null;
  }
}
