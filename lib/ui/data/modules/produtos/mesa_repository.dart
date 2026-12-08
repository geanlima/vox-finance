import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/sync/sync.dart';
import 'package:vox_finance/ui/core/service/mesa/conta_mesa.dart';
import 'package:vox_finance/ui/data/database/database_initializer.dart';
import 'package:vox_finance/ui/data/models/consumo_item.dart';
import 'package:vox_finance/ui/data/models/mesa.dart';

/// Uma mesa junto da conta dela, do jeito que a lista precisa mostrar.
class MesaComConta {
  final Mesa mesa;
  final ContaDaMesa conta;
  final int quantosItens;

  const MesaComConta({
    required this.mesa,
    required this.conta,
    required this.quantosItens,
  });
}

/// As contas abertas e o histórico delas.
class MesaRepository {
  Future<Database> get _db async => DatabaseInitializer.initialize();

  static const _colunas = '''
    m.*, e.nome AS nome_estabelecimento
  ''';

  /// As mesas abertas, da mais recente para a mais antiga.
  ///
  /// Com [idEstabelecimento], só as daquele local — é o histórico do lugar.
  Future<List<MesaComConta>> abertas({int? idEstabelecimento}) =>
      _listar(aberta: true, limite: 100, idEstabelecimento: idEstabelecimento);

  /// As mesas já fechadas, da mais recente para a mais antiga.
  Future<List<MesaComConta>> fechadas({
    int limite = 50,
    int? idEstabelecimento,
  }) => _listar(
    aberta: false,
    limite: limite,
    idEstabelecimento: idEstabelecimento,
  );

  Future<List<MesaComConta>> _listar({
    required bool aberta,
    required int limite,
    int? idEstabelecimento,
  }) async {
    final db = await _db;
    final filtroLocal =
        idEstabelecimento == null ? '' : 'AND m.id_estabelecimento = ?';

    final rows = await db.rawQuery('''
      SELECT $_colunas
      FROM mesas m
      LEFT JOIN estabelecimentos e ON e.id = m.id_estabelecimento
      WHERE m.aberta = ? $filtroLocal
      ORDER BY COALESCE(m.fechado_em, m.criado_em) DESC
      LIMIT ?
    ''', [
      aberta ? 1 : 0,
      if (idEstabelecimento != null) idEstabelecimento,
      limite,
    ]);

    // Uma consulta por mesa seria N+1, mas aqui N é o número de contas
    // abertas do usuário — uma, duas. Buscar os itens de todas de uma vez e
    // reagrupar em memória custaria mais código do que economiza.
    final resultado = <MesaComConta>[];
    for (final row in rows) {
      final mesa = Mesa.fromMap(row);
      final itens = await _itens(db, mesa.id!);
      resultado.add(
        MesaComConta(
          mesa: mesa,
          conta: calcularConta(
            itens,
            taxaServico: mesa.taxaServico,
            pessoas: mesa.pessoas,
          ),
          quantosItens: itens.length,
        ),
      );
    }

    return resultado;
  }

  Future<Mesa?> porId(int id) async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT $_colunas
      FROM mesas m
      LEFT JOIN estabelecimentos e ON e.id = m.id_estabelecimento
      WHERE m.id = ?
      LIMIT 1
    ''', [id]);

    return rows.isEmpty ? null : Mesa.fromMap(rows.first);
  }

  /// Cria ou atualiza a mesa. Devolve o id.
  ///
  /// Mesa fechada não se atualiza: lança [MesaFechadaException].
  Future<int> salvar(Mesa mesa) async {
    final db = await _db;
    final dados = mesa.toMap()..remove('id');

    if (mesa.id == null) {
      final id = await db.insert('mesas', dados);
      Sync.agendar();
      return id;
    }

    await exigirMesaAberta(db, mesa.id!);
    final id = await _atualizar(db, mesa.id!, dados);

    Sync.agendar();
    return id;
  }

  Future<int> _atualizar(
    Database db,
    int id,
    Map<String, Object?> dados,
  ) async {
    await db.update('mesas', dados, where: 'id = ?', whereArgs: [id]);
    return id;
  }

  /// Os itens de uma mesa, na ordem em que foram pedidos.
  Future<List<ConsumoItem>> itens(int idMesa) async => _itens(await _db, idMesa);

  Future<List<ConsumoItem>> _itens(DatabaseExecutor db, int idMesa) async {
    final rows = await db.query(
      'consumo_itens',
      where: 'id_mesa = ?',
      whereArgs: [idMesa],
      orderBy: 'id ASC',
    );

    return rows.map(ConsumoItem.fromMap).toList();
  }

  /// A conta de uma mesa, recalculada agora.
  Future<ContaDaMesa> conta(Mesa mesa) async {
    final doMesa = await itens(mesa.id!);
    return calcularConta(
      doMesa,
      taxaServico: mesa.taxaServico,
      pessoas: mesa.pessoas,
    );
  }

  /// Lança os itens escolhidos no cardápio na mesa.
  Future<void> adicionarItens(int idMesa, List<ConsumoItem> itens) async {
    final db = await _db;
    await db.transaction((txn) => adicionarItensNaMesa(txn, idMesa, itens));
    Sync.agendar();
  }

  /// Muda a quantidade de um item. Zero ou menos apaga o item.
  ///
  /// Item de mesa fechada não se mexe: lança [MesaFechadaException].
  Future<void> mudarQuantidade(int idItem, double quantidade) async {
    final db = await _db;
    await exigirMesaDoItemAberta(db, idItem);

    if (quantidade <= 0) {
      await db.delete('consumo_itens', where: 'id = ?', whereArgs: [idItem]);
    } else {
      await db.update(
        'consumo_itens',
        {'quantidade': quantidade},
        where: 'id = ?',
        whereArgs: [idItem],
      );
    }

    Sync.agendar();
  }

  /// Fecha a mesa, amarrando-a ao lançamento que a pagou.
  ///
  /// Os itens recebem o `id_lancamento` na mesma transação: é isso que faz o
  /// extrato da conta continuar abrindo pelo lançamento, como já abre para as
  /// contas lançadas antes de a mesa existir.
  Future<void> fechar({
    required int idMesa,
    required int idLancamento,
    required double valorPago,
  }) async {
    final db = await _db;
    final agora = DateTime.now().millisecondsSinceEpoch;

    // Fechar duas vezes criaria um segundo lançamento para a mesma conta e
    // sobrescreveria o `valor_pago` do primeiro. Acontece de verdade: dois
    // toques no botão, ou a mesma mesa aberta em dois aparelhos.
    await exigirMesaAberta(db, idMesa);

    await db.transaction((txn) async {
      await txn.update(
        'mesas',
        {
          'aberta': 0,
          'id_lancamento': idLancamento,
          'valor_pago': valorPago,
          'fechado_em': agora,
          'atualizado_em': agora,
        },
        where: 'id = ?',
        whereArgs: [idMesa],
      );

      await txn.update(
        'consumo_itens',
        {'id_lancamento': idLancamento},
        where: 'id_mesa = ?',
        whereArgs: [idMesa],
      );
    });

    Sync.agendar();
  }

  /// Apaga a mesa e o que foi consumido nela.
  ///
  /// Recusa mesa com lançamento associado, e mesa fechada: lança
  /// [MesaFechadaException]. Ver [exigirMesaApagavel].
  ///
  /// Apaga os itens à mão porque o projeto nunca liga `PRAGMA foreign_keys`,
  /// então o `ON DELETE CASCADE` do schema é só documentação.
  Future<void> deletar(int idMesa) async {
    final db = await _db;
    await exigirMesaApagavel(db, idMesa);

    await db.transaction((txn) async {
      await txn.delete(
        'consumo_itens',
        where: 'id_mesa = ?',
        whereArgs: [idMesa],
      );
      await txn.delete('mesas', where: 'id = ?', whereArgs: [idMesa]);
    });

    Sync.agendar();
  }
}

/// Acrescenta itens a uma mesa, juntando com o que já está lá.
///
/// Fica fora da classe para poder ser testado com um banco de memória, sem
/// `DatabaseInitializer` — que depende de `path_provider` e não roda em teste.
///
/// Recusa mesa fechada, e por isso a checagem está aqui e não só na classe:
/// é o único caminho pelo qual item entra numa mesa, então ninguém consegue
/// escapar dela por engano.
///
/// Pedir a segunda rodada de cerveja soma na linha que já existe em vez de
/// criar outra: a conta de uma mesa longa viraria uma lista de trinta linhas
/// repetidas, impossível de conferir. A linha é a mesma quando o produto (ou,
/// sem produto, o nome) e o preço unitário coincidem — preço diferente é
/// outra linha de propósito, porque é o que acontece quando o mesmo item sai
/// em tamanho ou promoção diferente.
Future<void> adicionarItensNaMesa(
  DatabaseExecutor db,
  int idMesa,
  List<ConsumoItem> itens,
) async {
  await exigirMesaAberta(db, idMesa);

  final existentes = await db.query(
    'consumo_itens',
    where: 'id_mesa = ?',
    whereArgs: [idMesa],
  );

  final porChave = <String, Map<String, Object?>>{};
  for (final row in existentes) {
    porChave[_chaveDoItem(
      idProduto: row['id_produto'] as int?,
      nome: (row['nome'] as String?) ?? '',
      preco: (row['preco_unitario'] as num?)?.toDouble() ?? 0,
    )] = row;
  }

  for (final item in itens) {
    final chave = _chaveDoItem(
      idProduto: item.idProduto,
      nome: item.nome,
      preco: item.precoUnitario,
    );
    final existente = porChave[chave];

    if (existente == null) {
      final dados = item.toMap()
        ..remove('id')
        ..['id_mesa'] = idMesa
        ..['id_lancamento'] = null;
      final id = await db.insert('consumo_itens', dados);

      // Entra no mapa para o caso de a mesma lista trazer o item duas vezes.
      porChave[chave] = {...dados, 'id': id};
      continue;
    }

    final nova =
        ((existente['quantidade'] as num?)?.toDouble() ?? 0) + item.quantidade;
    await db.update(
      'consumo_itens',
      {'quantidade': nova},
      where: 'id = ?',
      whereArgs: [existente['id']],
    );
    porChave[chave] = {...existente, 'quantidade': nova};
  }
}

String _chaveDoItem({
  required int? idProduto,
  required String nome,
  required double preco,
}) {
  final identidade = idProduto?.toString() ?? nome.trim().toLowerCase();
  return '$identidade|${(preco * 100).round()}';
}

/// Tentativa de mexer numa mesa que já foi fechada e paga.
///
/// É exceção, e não um retorno "não deu", porque não é um caso que a tela
/// escolhe: a tela já esconde os botões da mesa fechada. Isto aqui pega o que
/// escapou — sync que fechou a mesa em outro aparelho enquanto esta tela
/// estava aberta, toque duplo, tela antiga na pilha. Nesses casos, falhar alto
/// é melhor que gravar.
class MesaFechadaException implements Exception {
  final String mensagem;

  const MesaFechadaException([
    this.mensagem =
        'Esta mesa já foi fechada e paga, então não pode mais ser alterada.',
  ]);

  @override
  String toString() => mensagem;
}

/// A mesa existe e está aberta?
///
/// Mesa que não existe conta como não-aberta: quem ia mexer nela também não
/// deve seguir.
Future<bool> mesaEstaAberta(DatabaseExecutor db, int idMesa) async {
  final rows = await db.query(
    'mesas',
    columns: ['aberta'],
    where: 'id = ?',
    whereArgs: [idMesa],
    limit: 1,
  );

  return rows.isNotEmpty && ((rows.first['aberta'] as int?) ?? 0) == 1;
}

/// Deixa passar só se a mesa estiver aberta.
Future<void> exigirMesaAberta(DatabaseExecutor db, int idMesa) async {
  if (await mesaEstaAberta(db, idMesa)) return;
  throw const MesaFechadaException();
}

/// Deixa passar só se a mesa **do item** estiver aberta.
///
/// Item sem mesa passa: é conta lançada direto, de antes de a mesa existir, e
/// quem cuida dela é outro caminho.
Future<void> exigirMesaDoItemAberta(DatabaseExecutor db, int idItem) async {
  final rows = await db.query(
    'consumo_itens',
    columns: ['id_mesa'],
    where: 'id = ?',
    whereArgs: [idItem],
    limit: 1,
  );

  final idMesa = rows.isEmpty ? null : rows.first['id_mesa'] as int?;
  if (idMesa == null) return;

  await exigirMesaAberta(db, idMesa);
}

/// Deixa passar só se a mesa puder ser apagada.
///
/// Duas razões para recusar, e a ordem importa para o usuário entender qual
/// é: ter lançamento associado, e estar fechada.
///
/// O lançamento vem primeiro porque é a regra mais forte. Apagar a mesa
/// deixaria no financeiro uma despesa sem o extrato que diz o que foi
/// consumido — e é exatamente esse extrato que faz a despesa ser conferível
/// meses depois. O dinheiro já saiu; a conta que o explica não pode sumir.
Future<void> exigirMesaApagavel(DatabaseExecutor db, int idMesa) async {
  final rows = await db.query(
    'mesas',
    columns: ['aberta', 'id_lancamento'],
    where: 'id = ?',
    whereArgs: [idMesa],
    limit: 1,
  );

  if (rows.isEmpty) throw const MesaFechadaException();

  if (rows.first['id_lancamento'] != null) {
    throw const MesaFechadaException(
      'Esta mesa já virou lançamento, então não pode ser excluída. O '
      'lançamento ficaria sem o extrato do que foi consumido.',
    );
  }

  if (((rows.first['aberta'] as int?) ?? 0) != 1) {
    throw const MesaFechadaException();
  }
}
