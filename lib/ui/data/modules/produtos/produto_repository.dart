import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/sync/sync.dart';
import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';
import 'package:vox_finance/ui/data/database/database_initializer.dart';
import 'package:vox_finance/ui/data/models/produto.dart';

/// O catálogo de produtos lido de cardápio.
///
/// Como no resto do app, as consultas não sabem que o sync existe — os
/// gatilhos da v63 marcam a linha. O que este repositório faz a mais é
/// chamar [Sync.agendar] depois de gravar, para o produto lido no celular
/// aparecer na web sem esperar a próxima abertura do app.
class ProdutoRepository {
  Future<Database> get _db async => DatabaseInitializer.initialize();

  /// Lista o catálogo, opcionalmente filtrado por nome e por local.
  ///
  /// [idEstabelecimento] com valor lista só o cardápio daquele lugar;
  /// [semLocal] lista só o que não está em lugar nenhum.
  Future<List<Produto>> listar({
    String busca = '',
    int? idEstabelecimento,
    bool semLocal = false,
  }) async {
    final db = await _db;
    final termo = busca.trim();

    final condicoes = <String>[];
    final argumentos = <Object?>[];

    if (termo.isNotEmpty) {
      condicoes.add('p.nome LIKE ?');
      argumentos.add('%$termo%');
    }
    if (idEstabelecimento != null) {
      condicoes.add('p.id_estabelecimento = ?');
      argumentos.add(idEstabelecimento);
    } else if (semLocal) {
      condicoes.add('p.id_estabelecimento IS NULL');
    }

    final where = condicoes.isEmpty ? '' : 'WHERE ${condicoes.join(' AND ')}';

    final rows = await db.rawQuery('''
      SELECT p.*, e.nome AS nome_estabelecimento
      FROM produtos p
      LEFT JOIN estabelecimentos e ON e.id = p.id_estabelecimento
      $where
      ORDER BY p.id_estabelecimento IS NULL,
               e.nome COLLATE NOCASE,
               p.nome COLLATE NOCASE
    ''', argumentos);

    return rows.map(Produto.fromMap).toList();
  }

  /// O preço de cada produto de um local, indexado pelo nome em minúsculas.
  ///
  /// Serve à tela de confirmação: com isso ela diz, item a item, o que é
  /// produto novo e o que é troca de preço — antes de gravar qualquer coisa.
  Future<Map<String, double>> precosAtuais({int? idEstabelecimento}) async {
    final db = await _db;
    final rows = await db.query(
      'produtos',
      columns: ['nome', 'preco'],
      where: idEstabelecimento == null
          ? 'id_estabelecimento IS NULL'
          : 'id_estabelecimento = ?',
      whereArgs: idEstabelecimento == null ? null : [idEstabelecimento],
    );

    return {
      for (final r in rows)
        (r['nome'] as String).toLowerCase(): (r['preco'] as num).toDouble(),
    };
  }

  Future<int> salvar(Produto produto) async {
    final db = await _db;

    if (produto.id == null) {
      final dados = produto.toMap()..remove('id');
      final id = await db.insert('produtos', dados);
      produto.id = id;
      Sync.agendar();
      return id;
    }

    await db.update(
      'produtos',
      produto.toMap(),
      where: 'id = ?',
      whereArgs: [produto.id],
    );
    Sync.agendar();
    return produto.id!;
  }

  /// Grava os itens revisados de um cardápio no catálogo.
  ///
  /// A regra de fusão vive em [aplicarCardapioNoCatalogo]; aqui fica só a
  /// transação e o aviso ao sync.
  Future<ResultadoImportacao> importarDoCardapio(
    List<ItemCardapio> itens, {
    int? idEstabelecimento,
  }) async {
    if (itens.isEmpty) {
      return const ResultadoImportacao(novos: 0, atualizados: 0);
    }

    final db = await _db;

    // Uma transação só: são dezenas de itens por cardápio, e gravar um por um
    // fora dela faz a tela travar visivelmente no celular.
    final resultado = await db.transaction((txn) {
      return aplicarCardapioNoCatalogo(
        txn,
        itens,
        idEstabelecimento: idEstabelecimento,
      );
    });

    Sync.agendar();
    return resultado;
  }

  /// Quantos produtos não estão em local nenhum.
  Future<int> contarSemLocal() async => contarProdutosSemLocal(await _db);

  Future<void> deletar(int id) async {
    final db = await _db;
    await db.transaction((txn) => apagarProdutos(txn, idProduto: id));
    Sync.agendar();
  }

  /// Apaga o cardápio inteiro de um local. Devolve quantos foram apagados.
  Future<int> deletarDoEstabelecimento(int idEstabelecimento) async {
    final db = await _db;
    final apagados = await db.transaction(
      (txn) => apagarProdutos(txn, idEstabelecimento: idEstabelecimento),
    );
    if (apagados > 0) Sync.agendar();
    return apagados;
  }

  /// Apaga todos os produtos que não estão em local nenhum.
  Future<int> deletarSemLocal() async {
    final db = await _db;
    final apagados = await db.transaction(
      (txn) => apagarProdutos(txn, semLocal: true),
    );
    if (apagados > 0) Sync.agendar();
    return apagados;
  }

  /// Põe num local todos os produtos que hoje não têm nenhum.
  Future<int> moverSemLocalPara(int idEstabelecimento) async {
    final db = await _db;
    final movidos = await db.update(
      'produtos',
      {
        'id_estabelecimento': idEstabelecimento,
        'atualizado_em': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id_estabelecimento IS NULL',
    );

    if (movidos > 0) Sync.agendar();
    return movidos;
  }
}

/// Quanto do cardápio era novidade e quanto já estava no catálogo.
class ResultadoImportacao {
  final int novos;
  final int atualizados;

  const ResultadoImportacao({required this.novos, required this.atualizados});

  int get total => novos + atualizados;
}

/// Funde os itens de um cardápio no catálogo, dentro da transação de quem
/// chama.
///
/// Item que já existe com o mesmo nome no mesmo local tem o preço atualizado
/// em vez de virar linha nova: fotografar o cardápio outra vez no mês
/// seguinte é exatamente como se atualiza preço, e duplicar a `Mussarela` a
/// cada foto tornaria a lista inútil em pouco tempo.
///
/// Recebe o [DatabaseExecutor] em vez de abrir o banco para poder ser testada
/// sem `path_provider`, que não existe em `flutter test`.
Future<ResultadoImportacao> aplicarCardapioNoCatalogo(
  DatabaseExecutor db,
  List<ItemCardapio> itens, {
  int? idEstabelecimento,
}) async {
  final agora = DateTime.now().millisecondsSinceEpoch;

  var novos = 0;
  var atualizados = 0;

  for (final item in itens) {
    final nome = item.nome.trim();
    if (nome.isEmpty) continue;

    final existentes = await db.query(
      'produtos',
      columns: ['id'],
      where: idEstabelecimento == null
          ? 'nome = ? COLLATE NOCASE AND id_estabelecimento IS NULL'
          : 'nome = ? COLLATE NOCASE AND id_estabelecimento = ?',
      whereArgs: idEstabelecimento == null
          ? [nome]
          : [nome, idEstabelecimento],
      limit: 1,
    );

    if (existentes.isEmpty) {
      await db.insert('produtos', {
        'nome': nome,
        'preco': item.preco,
        'id_estabelecimento': idEstabelecimento,
        'criado_em': agora,
        'atualizado_em': agora,
      });
      novos++;
      continue;
    }

    await db.update(
      'produtos',
      {'preco': item.preco, 'atualizado_em': agora},
      where: 'id = ?',
      whereArgs: [existentes.first['id']],
    );
    atualizados++;
  }

  return ResultadoImportacao(novos: novos, atualizados: atualizados);
}

/// Quantos produtos ficaram sem local.
///
/// A tela de Locais usa isto para decidir se mostra a porta "Sem local". Sem
/// ela, produto importado antes de haver cadastro de lugar — ou com "sem
/// local" escolhido na importação — não teria mais tela onde aparecer, já que
/// o cardápio agora só se abre por local.
Future<int> contarProdutosSemLocal(DatabaseExecutor db) async {
  final linhas = await db.rawQuery(
    'SELECT COUNT(*) AS total FROM produtos WHERE id_estabelecimento IS NULL',
  );

  return (linhas.first['total'] as int?) ?? 0;
}

/// Apaga produtos e solta o histórico de consumo que apontava para eles.
///
/// Exatamente um dos filtros: [idProduto], [idEstabelecimento] ou [semLocal].
/// Devolve quantos foram apagados.
///
/// Soltar o `id_produto` dos itens já consumidos é o ponto desta função. A
/// conta de março guarda o nome e o preço do que foi pedido em cópia própria,
/// então ela continua inteira sem o produto — mas um `id_produto` apontando
/// para linha que não existe mais é lixo que viaja no sync e confunde
/// qualquer consulta futura que tente juntar os dois. O `ON DELETE SET NULL`
/// do schema não faz isso sozinho: o projeto nunca liga `PRAGMA foreign_keys`.
Future<int> apagarProdutos(
  DatabaseExecutor db, {
  int? idProduto,
  int? idEstabelecimento,
  bool semLocal = false,
}) async {
  final filtros = [idProduto != null, idEstabelecimento != null, semLocal];
  if (filtros.where((f) => f).length != 1) {
    throw ArgumentError('Informe exatamente um filtro para apagar produtos.');
  }

  final (where, argumentos) = switch ((idProduto, idEstabelecimento)) {
    (final id?, _) => ('id = ?', <Object?>[id]),
    (_, final local?) => ('id_estabelecimento = ?', <Object?>[local]),
    _ => ('id_estabelecimento IS NULL', <Object?>[]),
  };

  final alvos = await db.query(
    'produtos',
    columns: ['id'],
    where: where,
    whereArgs: argumentos,
  );
  if (alvos.isEmpty) return 0;

  final ids = alvos.map((r) => r['id'] as int).toList();
  final marcadores = List.filled(ids.length, '?').join(',');

  await db.rawUpdate(
    'UPDATE consumo_itens SET id_produto = NULL '
    'WHERE id_produto IN ($marcadores)',
    ids,
  );

  return db.delete('produtos', where: where, whereArgs: argumentos);
}
