/// Compara o que foi lido do arquivo com o que ja esta no banco, antes de
/// gravar qualquer coisa.
///
/// **Por que isto existe.** O usuario deste app digita lancamento todo dia. Se
/// a importacao gravasse o extrato inteiro, o mes dele dobraria de tamanho e
/// o estrago seria pior do que o atraso que a importacao vem resolver --
/// desfazer cinquenta duplicatas a mao e inviavel, e o relatorio fica errado
/// sem que nada avise.
///
/// Recebe o banco por parametro, como [limparHistoricoAnteriorA] e o servico
/// de renda fixa: a tela precisa rodar leitura e gravacao na mesma transacao,
/// e assim a regra -- que e a parte que da errado -- fica testavel sem
/// aparelho.
library;

import 'package:sqflite/sqflite.dart';

import 'package:vox_finance/ui/core/enum/categoria.dart';
import 'package:vox_finance/ui/core/enum/forma_pagamento.dart';
import 'package:vox_finance/ui/core/service/importacao/movimento_importado.dart';


/// Janela, em dias, dentro da qual duas datas contam como a mesma.
///
/// Tres dias e o que cobre o caso comum: a compra no debito aparece no extrato
/// no dia, mas a do credito, o boleto e o Pix agendado liquidam um a tres dias
/// depois do dia em que o usuario anotou. Alargar mais comecaria a casar a
/// mensalidade de um mes com a do mes seguinte quando os valores sao iguais,
/// que e justamente o caso em que o erro passa sem ser notado.
const int kJanelaConciliacaoDias = 3;

/// Diferenca aceita entre dois valores para conta-los como o mesmo.
///
/// Meio centavo: valor vem de `REAL` no SQLite e de texto no arquivo, e
/// comparar `double` por igualdade erra por representacao binaria.
const double kToleranciaValor = 0.005;

/// O que a importacao vai fazer com cada linha lida.
enum ClassificacaoMovimento {
  /// Nao existe no banco: entra marcado.
  novo,

  /// Ha um lancamento parecido no periodo. Entra **desmarcado** -- entre
  /// deixar de importar uma compra e importa-la duas vezes, a primeira o
  /// usuario percebe na hora e corrige em dez segundos.
  provavelDuplicata,

  /// Este identificador de banco ja foi importado antes. Nao e palpite: e o
  /// mesmo movimento, e nao ha o que decidir.
  jaImportado,
}

/// Uma linha lida com o veredito da conciliacao.
class MovimentoConciliado {
  final MovimentoImportado movimento;
  final ClassificacaoMovimento classificacao;

  /// O lancamento do banco que se parece com este movimento, quando ha um.
  final int? idLancamentoParecido;

  /// A descricao desse lancamento, para a tela poder mostrar lado a lado o
  /// que o usuario digitou e o que o banco mandou.
  final String? descricaoParecida;

  /// A data dele, pelo mesmo motivo: casar com dois dias de diferenca e
  /// normal, e ver a diferenca e o que permite ao usuario discordar.
  final DateTime? dataParecida;

  /// Categoria sugerida, adivinhada pela descricao do banco.
  ///
  /// E so um palpite, e a tela deixa trocar. O palpite vale mais que
  /// "Outros" para todos: quem importa trinta linhas nao vai classificar
  /// trinta a mao, e categoria errada em bloco e o que faz o usuario
  /// abandonar o grafico.
  final Categoria categoriaSugerida;

  const MovimentoConciliado({
    required this.movimento,
    required this.classificacao,
    required this.categoriaSugerida,
    this.idLancamentoParecido,
    this.descricaoParecida,
    this.dataParecida,
  });

  /// Vem marcado na tela de conferencia?
  bool get marcadoPorPadrao => classificacao == ClassificacaoMovimento.novo;

  MovimentoConciliado comCategoria(Categoria categoria) => MovimentoConciliado(
    movimento: movimento,
    classificacao: classificacao,
    categoriaSugerida: categoria,
    idLancamentoParecido: idLancamentoParecido,
    descricaoParecida: descricaoParecida,
    dataParecida: dataParecida,
  );
}

/// O resultado da conciliacao inteira, com as contas que a tela precisa.
class ResultadoConciliacao {
  final List<MovimentoConciliado> movimentos;

  const ResultadoConciliacao(this.movimentos);

  Iterable<MovimentoConciliado> get novos => movimentos.where(
    (m) => m.classificacao == ClassificacaoMovimento.novo,
  );
  Iterable<MovimentoConciliado> get duplicatas => movimentos.where(
    (m) => m.classificacao == ClassificacaoMovimento.provavelDuplicata,
  );
  Iterable<MovimentoConciliado> get jaImportados => movimentos.where(
    (m) => m.classificacao == ClassificacaoMovimento.jaImportado,
  );

  bool get vazio => movimentos.isEmpty;

  /// Nada a fazer: tudo que o arquivo traz ja esta no app.
  bool get nadaNovo => novos.isEmpty;
}

/// Um lancamento do banco considerado como candidato a duplicata.
class _Candidato {
  final int id;
  final double valor;
  final DateTime data;
  final String descricao;
  final int tipoMovimento;
  bool usado = false;

  _Candidato({
    required this.id,
    required this.valor,
    required this.data,
    required this.descricao,
    required this.tipoMovimento,
  });
}

/// Classifica cada movimento lido diante do que o banco ja tem.
///
/// [idConta] e [idCartao] restringem os candidatos ao destino escolhido quando
/// informados. Ficam opcionais porque lancamento digitado a mao muitas vezes
/// nao tem conta nenhuma preenchida, e exigir que tivesse faria a conciliacao
/// nao achar justamente o que ela existe para achar -- por isso o que nao tem
/// destino algum tambem entra como candidato.
Future<ResultadoConciliacao> conciliarMovimentos(
  DatabaseExecutor db, {
  required List<MovimentoImportado> movimentos,
  int? idConta,
  int? idCartao,
  int janelaDias = kJanelaConciliacaoDias,
}) async {
  if (movimentos.isEmpty) return const ResultadoConciliacao([]);

  final jaVistos = await _idsExternosJaNoBanco(db, movimentos);
  final candidatos = await _candidatos(
    db,
    movimentos: movimentos,
    idConta: idConta,
    idCartao: idCartao,
    janelaDias: janelaDias,
  );

  // Identificadores repetidos **dentro do proprio arquivo** tambem contam: ha
  // exportador que emite a mesma transacao duas vezes, e as duas sao a mesma.
  final idsNesteArquivo = <String>{};

  final resultado = <MovimentoConciliado>[];
  for (final mov in movimentos) {
    final categoria = CategoriaService.fromDescricao(mov.descricao);
    final id = mov.idBanco;

    if (id != null && (jaVistos.contains(id) || idsNesteArquivo.contains(id))) {
      resultado.add(
        MovimentoConciliado(
          movimento: mov,
          classificacao: ClassificacaoMovimento.jaImportado,
          categoriaSugerida: categoria,
        ),
      );
      continue;
    }
    if (id != null) idsNesteArquivo.add(id);

    final parecido = _melhorCandidato(mov, candidatos, janelaDias);
    if (parecido == null) {
      resultado.add(
        MovimentoConciliado(
          movimento: mov,
          classificacao: ClassificacaoMovimento.novo,
          categoriaSugerida: categoria,
        ),
      );
      continue;
    }

    // Um lancamento do banco casa com um movimento e so um. Sem isto, duas
    // compras iguais no mesmo dia -- dois cafes de R$ 8 -- apontariam para o
    // mesmo lancamento e a segunda seria descartada como duplicata embora
    // tenha acontecido de verdade.
    parecido.usado = true;

    resultado.add(
      MovimentoConciliado(
        movimento: mov,
        classificacao: ClassificacaoMovimento.provavelDuplicata,
        categoriaSugerida: categoria,
        idLancamentoParecido: parecido.id,
        descricaoParecida: parecido.descricao,
        dataParecida: parecido.data,
      ),
    );
  }

  return ResultadoConciliacao(resultado);
}

/// Quais dos identificadores do arquivo o banco ja conhece.
Future<Set<String>> _idsExternosJaNoBanco(
  DatabaseExecutor db,
  List<MovimentoImportado> movimentos,
) async {
  final ids = {
    for (final m in movimentos)
      if (m.idBanco != null) m.idBanco!,
  };
  if (ids.isEmpty) return const {};

  final marcadores = List.filled(ids.length, '?').join(',');
  final linhas = await db.rawQuery(
    'SELECT DISTINCT id_externo FROM lancamentos '
    'WHERE id_externo IN ($marcadores) AND COALESCE(sync_excluido, 0) = 0',
    ids.toList(),
  );
  return {
    for (final l in linhas)
      if (l['id_externo'] != null) l['id_externo'] as String,
  };
}

/// Os lancamentos do banco que podem ser a mesma coisa que o arquivo traz.
///
/// Busca uma faixa de datas de uma vez, e nao um `SELECT` por movimento: um
/// extrato de mes tem umas duzentas linhas, e duzentas consultas numa
/// transacao aberta travariam a tela.
Future<List<_Candidato>> _candidatos(
  DatabaseExecutor db, {
  required List<MovimentoImportado> movimentos,
  required int? idConta,
  required int? idCartao,
  required int janelaDias,
}) async {
  var inicio = movimentos.first.data;
  var fim = movimentos.first.data;
  for (final m in movimentos) {
    if (m.data.isBefore(inicio)) inicio = m.data;
    if (m.data.isAfter(fim)) fim = m.data;
  }
  final de = inicio.subtract(Duration(days: janelaDias + 1));
  final ate = fim.add(Duration(days: janelaDias + 1));

  final where = StringBuffer(
    'data_hora >= ? AND data_hora <= ? AND COALESCE(sync_excluido, 0) = 0',
  );
  final args = <Object?>[de.millisecondsSinceEpoch, ate.millisecondsSinceEpoch];

  // Lancamento sem destino preenchido entra sempre: e o formato tipico do que
  // foi digitado as pressas, que e exatamente o que se quer nao duplicar.
  if (idConta != null) {
    where.write(' AND (id_conta = ? OR (id_conta IS NULL AND id_cartao IS NULL))');
    args.add(idConta);
  } else if (idCartao != null) {
    where.write(' AND (id_cartao = ? OR (id_conta IS NULL AND id_cartao IS NULL))');
    args.add(idCartao);
  }

  final linhas = await db.query(
    'lancamentos',
    columns: ['id', 'valor', 'data_hora', 'descricao', 'tipo_movimento'],
    where: where.toString(),
    whereArgs: args,
  );

  return [
    for (final l in linhas)
      if (l['id'] != null)
        _Candidato(
          id: l['id'] as int,
          valor: (l['valor'] as num?)?.toDouble() ?? 0,
          data: DateTime.fromMillisecondsSinceEpoch(
            (l['data_hora'] as num?)?.toInt() ?? 0,
          ),
          descricao: (l['descricao'] as String?) ?? '',
          tipoMovimento: (l['tipo_movimento'] as num?)?.toInt() ?? 1,
        ),
  ];
}

/// O candidato que melhor explica este movimento, ou nulo se nenhum serve.
///
/// Valor e data **eliminam**; descricao so **desempata**. A ordem e a regra do
/// recurso: a descricao que o banco manda ("DEB VISA ELECTRON 4453") quase
/// nunca se parece com a que o usuario digitou ("almoco"), e exigir semelhanca
/// de texto faria a conciliacao achar que nada e duplicata -- o pior dos dois
/// erros possiveis aqui. Entre varios candidatos iguais em valor e data, a
/// descricao e o unico sinal que resta.
_Candidato? _melhorCandidato(
  MovimentoImportado mov,
  List<_Candidato> candidatos,
  int janelaDias,
) {
  final tipoEsperado = mov.ehSaida ? 1 : 0;

  _Candidato? melhor;
  var melhorNota = -1.0;

  for (final c in candidatos) {
    if (c.usado) continue;
    if (c.tipoMovimento != tipoEsperado) continue;
    if ((c.valor - mov.valor).abs() > kToleranciaValor) continue;

    final dias = _diasDeDiferenca(c.data, mov.data);
    if (dias > janelaDias) continue;

    // Dia exato vale mais que dia proximo, e texto parecido desempata o resto.
    final nota =
        (janelaDias - dias) * 2.0 +
        _semelhanca(c.descricao, mov.descricao) * 3.0;
    if (nota > melhorNota) {
      melhorNota = nota;
      melhor = c;
    }
  }
  return melhor;
}

int _diasDeDiferenca(DateTime a, DateTime b) {
  final da = DateTime(a.year, a.month, a.day);
  final db = DateTime(b.year, b.month, b.day);
  return da.difference(db).inDays.abs();
}

/// Quanto dois textos se parecem, de 0 a 1.
///
/// Conta palavras em comum em vez de distancia de edicao: o que os dois textos
/// compartilham, quando compartilham algo, e o nome do estabelecimento
/// ("PADARIA SAO JOAO" contra "padaria"), e nao a forma das letras. Palavra de
/// uma letra sai fora porque `DEB`, `D` e numero de terminal nao dizem nada
/// sobre o que foi comprado.
double _semelhanca(String a, String b) {
  final pa = _palavras(a);
  final pb = _palavras(b);
  if (pa.isEmpty || pb.isEmpty) return 0;

  final comuns = pa.intersection(pb).length;
  if (comuns == 0) return 0;

  // Divide pelo menor conjunto: "padaria" dentro de "compra padaria sao joao
  // cartao" e uma identificacao boa, e dividir pela uniao puniria o texto
  // curto que o usuario digitou justamente por ser curto.
  final menor = pa.length < pb.length ? pa.length : pb.length;
  return comuns / menor;
}

Set<String> _palavras(String texto) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const para = 'aaaaaeeeeiiiiooooouuuucn';
  final sb = StringBuffer();
  for (final c in texto.toLowerCase().split('')) {
    final i = de.indexOf(c);
    sb.write(i >= 0 ? para[i] : c);
  }
  return {
    for (final p in sb.toString().split(RegExp(r'[^a-z0-9]+')))
      if (p.length > 1) p,
  };
}

/// Grava os movimentos aprovados como lancamentos.
///
/// Recebe `DatabaseExecutor` pelo mesmo motivo da conciliacao: a tela chama
/// isto dentro de uma transacao, para que uma falha no meio nao deixe metade
/// do extrato importado -- e metade importada e o pior estado possivel, porque
/// o usuario nao tem como saber onde parou.
///
/// Cada movimento guarda o `id_externo`; e isso que faz a reimportacao do
/// mesmo arquivo nao duplicar nada, mesmo que o usuario tenha editado valor e
/// descricao do lancamento no meio.
Future<int> gravarMovimentosImportados(
  DatabaseExecutor db, {
  required List<MovimentoConciliado> aprovados,
  int? idConta,
  int? idCartao,
}) async {
  var gravados = 0;

  for (final item in aprovados) {
    final mov = item.movimento;
    await db.insert('lancamentos', {
      'valor': mov.valor,
      'descricao': mov.descricao,
      // Importado de extrato nao diz como foi pago. `debito` para conta e
      // `credito` para cartao e o que o destino escolhido garante; sem destino
      // sobra `outros`, que e honesto em vez de palpite.
      'forma_pagamento':
          idCartao != null
              ? FormaPagamento.credito.index
              : idConta != null
              ? FormaPagamento.debito.index
              : FormaPagamento.outros.index,
      'data_hora': mov.data.millisecondsSinceEpoch,
      'pagamento_fatura': 0,
      // Extrato e historico: o que esta nele ja aconteceu e ja saiu da conta.
      'pago': 1,
      'data_pagamento': mov.data.millisecondsSinceEpoch,
      'categoria': item.categoriaSugerida.index,
      'tipo_movimento': mov.ehSaida ? 1 : 0,
      'tipo_despesa': 1,
      'id_conta': idConta,
      'id_cartao': idCartao,
      'id_externo': mov.idBanco,
    });
    gravados++;
  }

  return gravados;
}
