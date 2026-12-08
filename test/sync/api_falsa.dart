import 'package:vox_finance/sync/sync_api_cliente.dart';
import 'package:vox_finance/sync/sync_contratos.dart';
import 'package:vox_finance/sync/sync_erros.dart';
import 'package:vox_finance/sync/sync_registry.dart';

/// [SyncApi] de mentira, para o motor ser testado sem rede e sem servidor.
///
/// Guarda tudo o que recebeu, porque metade do que interessa testar e
/// justamente **o que o app manda**: a FK traduzida, a ordem pai-antes-de-
/// filho, a PK local ausente.
class ApiFalsa implements SyncApi {
  /// Cada envio que o motor fez, na ordem.
  final List<List<Mudanca>> envios = [];

  /// Cursores que o motor pediu no pull, na ordem.
  final List<int> cursoresPedidos = [];

  /// Respostas a dar aos envios, em ordem. Vazio = aceita tudo.
  final List<EnviarResposta> respostasEnvio = [];

  /// Paginas a entregar no pull, em ordem. Vazio = nada novo.
  final List<ReceberResposta> paginas = [];

  /// Roda antes de responder ao envio. Serve para simular o usuario editando
  /// a linha enquanto o lote esta na rede.
  Future<void> Function(List<Mudanca>)? antesDeResponder;

  /// Quando definido, toda chamada estoura com este erro.
  SyncErro? falha;

  @override
  Future<List<String>> tabelas() async {
    if (falha != null) throw falha!;
    return kSyncTables.map((t) => t.nome).toList(growable: false);
  }

  @override
  Future<EnviarResposta> enviar({
    required String aparelho,
    required List<Mudanca> mudancas,
  }) async {
    if (falha != null) throw falha!;
    envios.add(List.of(mudancas));
    await antesDeResponder?.call(mudancas);

    if (respostasEnvio.isNotEmpty) return respostasEnvio.removeAt(0);
    return EnviarResposta(cursor: envios.length, aceitas: mudancas.length);
  }

  @override
  Future<ReceberResposta> receber({
    required int cursor,
    required int limite,
    required String aparelho,
  }) async {
    if (falha != null) throw falha!;
    cursoresPedidos.add(cursor);

    if (paginas.isNotEmpty) return paginas.removeAt(0);
    return ReceberResposta(cursor: cursor, temMais: false);
  }
}
