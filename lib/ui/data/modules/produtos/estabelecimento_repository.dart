import 'package:sqflite/sqflite.dart';
import 'package:vox_finance/sync/sync.dart';
import 'package:vox_finance/ui/data/database/database_initializer.dart';
import 'package:vox_finance/ui/data/models/estabelecimento.dart';

/// Os lugares onde se consome.
class EstabelecimentoRepository {
  Future<Database> get _db async => DatabaseInitializer.initialize();

  Future<List<Estabelecimento>> listar() async {
    final db = await _db;
    final rows = await db.query(
      'estabelecimentos',
      orderBy: 'nome COLLATE NOCASE',
    );
    return rows.map(Estabelecimento.fromMap).toList();
  }

  /// A lista da tela: cada lugar com quantos produtos já tem.
  ///
  /// LEFT JOIN, e não duas consultas: lugar recém-cadastrado ainda não tem
  /// produto nenhum e é justamente ele que o usuário quer ver para importar
  /// o cardápio.
  /// Os locais com o tamanho do cardápio e o histórico de mesas de cada um.
  ///
  /// A consulta vive em [lerLocaisComContagem], fora da classe, para poder
  /// ser testada com banco de memória.
  Future<List<EstabelecimentoComContagem>> listarComContagem() async =>
      lerLocaisComContagem(await _db);

  Future<Estabelecimento?> porId(int id) async {
    final db = await _db;
    final rows = await db.query(
      'estabelecimentos',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Estabelecimento.fromMap(rows.first);
  }

  /// Procura pelo nome, ignorando caixa.
  ///
  /// Usado antes de criar: dois "Barraca Mar e Sol" partiriam o catálogo do
  /// mesmo lugar em dois, que é o problema que a v66 veio resolver.
  Future<Estabelecimento?> porNome(String nome) async {
    final limpo = nome.trim();
    if (limpo.isEmpty) return null;

    final db = await _db;
    final rows = await db.query(
      'estabelecimentos',
      where: 'nome = ? COLLATE NOCASE',
      whereArgs: [limpo],
      limit: 1,
    );
    return rows.isEmpty ? null : Estabelecimento.fromMap(rows.first);
  }

  Future<int> salvar(Estabelecimento local) async {
    final db = await _db;

    if (local.id == null) {
      final dados = local.toMap()..remove('id');
      final id = await db.insert('estabelecimentos', dados);
      local.id = id;
      Sync.agendar();
      return id;
    }

    await db.update(
      'estabelecimentos',
      local.toMap(),
      where: 'id = ?',
      whereArgs: [local.id],
    );
    Sync.agendar();
    return local.id!;
  }

  /// Cria o lugar se ainda não existir, e devolve o id.
  Future<int> garantir(String nome) async {
    final existente = await porNome(nome);
    if (existente?.id != null) return existente!.id!;

    final agora = DateTime.now();
    return salvar(Estabelecimento(
      nome: nome.trim(),
      criadoEm: agora,
      atualizadoEm: agora,
    ));
  }

  /// Apaga o lugar; os produtos dele ficam sem local, não somem.
  ///
  /// Apagar o cardápio junto seria destruir preço que o usuário conferiu à
  /// mão, por causa de um toque num lugar errado.
  /// Apaga o local, soltando o que apontava para ele.
  ///
  /// A regra vive em [apagarLocalSoltandoVinculos]; aqui fica só a transação e
  /// o aviso ao sync.
  Future<void> deletar(int id) async {
    final db = await _db;
    await db.transaction((txn) => apagarLocalSoltandoVinculos(txn, id));
    Sync.agendar();
  }
}

/// Lê os locais com contagem de produtos e histórico de mesas.
///
/// Produtos e mesas vêm em consultas separadas, e não num JOIN só, porque dois
/// LEFT JOIN na mesma linha multiplicam as linhas entre si: um local com 30
/// produtos e 4 mesas viraria 120 linhas, e o `COUNT` mentiria nos dois lados.
/// Duas varreduras de tabelas pequenas custam menos que acertar isso com
/// subconsultas.
Future<List<EstabelecimentoComContagem>> lerLocaisComContagem(
  DatabaseExecutor db,
) async {
  final rows = await db.rawQuery('''
    SELECT e.*, COUNT(p.id) AS total_produtos
    FROM estabelecimentos e
    LEFT JOIN produtos p ON p.id_estabelecimento = e.id
    GROUP BY e.id
    ORDER BY e.nome COLLATE NOCASE
  ''');

  final historico = await db.rawQuery('''
    SELECT id_estabelecimento AS id,
           COUNT(*) AS total_mesas,
           COALESCE(SUM(valor_pago), 0) AS total_pago,
           MAX(COALESCE(fechado_em, criado_em)) AS ultima
    FROM mesas
    WHERE id_estabelecimento IS NOT NULL
    GROUP BY id_estabelecimento
  ''');

  final porLocal = {for (final h in historico) h['id'] as int: h};

  return rows.map((r) {
    final h = porLocal[r['id'] as int?];
    final ultima = h?['ultima'] as int?;

    return EstabelecimentoComContagem(
      local: Estabelecimento.fromMap(r),
      produtos: (r['total_produtos'] as int?) ?? 0,
      mesas: (h?['total_mesas'] as int?) ?? 0,
      totalPago: (h?['total_pago'] as num?)?.toDouble() ?? 0,
      ultimaVisita: ultima == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(ultima),
    );
  }).toList();
}

/// Apaga um local e solta tudo que apontava para ele.
///
/// Nada é apagado em cascata de propósito: produto tem histórico de consumo
/// atrás dele e mesa fechada tem lançamento. Perder o lugar onde algo foi
/// comprado é aceitável; perder o que foi comprado, não.
///
/// `PRAGMA foreign_keys` nunca é ligado neste projeto, então o
/// `ON DELETE SET NULL` do schema é só documentação — quem solta os vínculos é
/// esta função. Esquecer uma tabela aqui deixa linha apontando para local que
/// não existe, e ela desaparece de qualquer contagem sem erro nenhum.
Future<void> apagarLocalSoltandoVinculos(
  DatabaseExecutor db,
  int idEstabelecimento,
) async {
  for (final tabela in ['produtos', 'mesas']) {
    await db.update(
      tabela,
      {'id_estabelecimento': null},
      where: 'id_estabelecimento = ?',
      whereArgs: [idEstabelecimento],
    );
  }

  await db.delete(
    'estabelecimentos',
    where: 'id = ?',
    whereArgs: [idEstabelecimento],
  );
}
