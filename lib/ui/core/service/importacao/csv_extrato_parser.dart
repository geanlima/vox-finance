/// Le um extrato ou fatura em CSV e devolve os movimentos.
///
/// **Nao existe "o CSV do banco".** Cada banco escolhe separador (`;` no
/// Itau e no Bradesco, `,` no Nubank), ordem das colunas, se tem cabecalho,
/// se manda saldo numa coluna extra e quantas linhas de titulo vem antes de
/// comecar o extrato. Exigir um formato unico aqui seria recusar a maior parte
/// dos arquivos que o usuario tem na mao.
///
/// Por isso o leitor **descobre** a estrutura em vez de assumi-la: o cabecalho
/// manda quando existe, e quando nao existe cada linha e lida pelo que ela e
/// -- a celula que e data e a data, a que tem centavos e o valor, a maior
/// celula de texto e a descricao. Linha que nao tem data nao e movimento, e e
/// assim que titulo, cabecalho e rodape saem sozinhos, sem lista de palavras
/// para manter.
library;

import 'package:vox_finance/ui/core/service/importacao/movimento_importado.dart';


/// Separadores que valem a pena testar, na ordem de preferencia em caso de
/// empate: `;` primeiro porque e o que o Excel em portugues escreve.
const List<String> _separadoresCandidatos = [';', '\t', ','];

/// Quantas linhas do inicio sao consideradas ao procurar o cabecalho.
///
/// Extrato de banco vem com titulo, CNPJ, periodo e linha vazia antes da
/// tabela; passando daqui ja nao e cabecalho, e procurar mais longe acharia
/// palavra parecida no meio dos dados.
const int _linhasParaAcharCabecalho = 25;

/// Transforma o conteudo de um arquivo CSV na lista de movimentos.
List<MovimentoImportado> lerCsvExtrato(String conteudo) {
  final linhas = _linhasUteis(conteudo);
  if (linhas.isEmpty) return const [];

  final separador = _descobrirSeparador(linhas);
  final tabela = [for (final l in linhas) _campos(l, separador)];

  final mapa = _acharCabecalho(tabela);

  final movimentos = <MovimentoImportado>[];
  for (var i = 0; i < tabela.length; i++) {
    if (mapa != null && i <= mapa.linha) continue;
    final mov = _lerLinha(tabela[i], mapa);
    if (mov != null) movimentos.add(mov);
  }
  return movimentos;
}

/// Onde estao as colunas, quando o arquivo tem cabecalho.
class _Mapa {
  final int linha;
  final int? data;
  final int? valor;
  final int? descricao;
  final int? id;

  const _Mapa({
    required this.linha,
    this.data,
    this.valor,
    this.descricao,
    this.id,
  });

  /// Sem data e sem valor nomeados o cabecalho nao serve para nada, e a
  /// leitura por heuristica acerta mais do que um mapa pela metade.
  bool get utilizavel => data != null && valor != null;
}

List<String> _linhasUteis(String conteudo) {
  // O BOM do UTF-8 vira caractere invisivel na primeira celula e estragaria a
  // comparacao do cabecalho e a leitura da primeira data.
  final limpo = conteudo.replaceFirst('﻿', '');
  return [
    for (final l in limpo.split(RegExp(r'\r\n|\n|\r')))
      if (l.trim().isNotEmpty) l,
  ];
}

/// Escolhe o separador pelo que divide o arquivo de forma mais consistente.
///
/// Contar qual aparece mais nao resolve: num arquivo com virgula decimal o
/// `,` aparece em toda linha de valor e venceria o `;` que e o separador de
/// verdade. O que distingue separador de pontuacao e a **regularidade** -- o
/// separador produz o mesmo numero de colunas em todas as linhas de dados.
String _descobrirSeparador(List<String> linhas) {
  final amostra = linhas.take(40).toList();

  String melhor = _separadoresCandidatos.first;
  var melhorNota = -1.0;

  for (final sep in _separadoresCandidatos) {
    final contagens = [
      for (final l in amostra)
        if (_contarFora(l, sep) > 0) _contarFora(l, sep),
    ];
    if (contagens.isEmpty) continue;

    // Moda: quantas linhas concordam sobre o numero de colunas.
    final frequencia = <int, int>{};
    for (final c in contagens) {
      frequencia[c] = (frequencia[c] ?? 0) + 1;
    }
    final maior = frequencia.values.reduce((a, b) => a > b ? a : b);
    final colunas = frequencia.entries.firstWhere((e) => e.value == maior).key;

    // Concordancia pesa mais que numero de colunas, mas duas colunas de empate
    // perdem para quatro: separador errado tende a dividir pouco.
    final nota = maior * 10.0 + colunas;
    if (nota > melhorNota) {
      melhorNota = nota;
      melhor = sep;
    }
  }
  return melhor;
}

int _contarFora(String linha, String separador) {
  var dentro = false;
  var total = 0;
  for (var i = 0; i < linha.length; i++) {
    final c = linha[i];
    if (c == '"') {
      dentro = !dentro;
    } else if (!dentro && c == separador) {
      total++;
    }
  }
  return total;
}

/// Quebra a linha em celulas, respeitando aspas.
///
/// Aspas importam porque descricao de banco tem o separador dentro
/// ("PAGAMENTO FORNECEDOR, LTDA"); sem isso a linha ganharia uma coluna
/// fantasma e o valor seria lido da celula errada.
List<String> _campos(String linha, String separador) {
  final campos = <String>[];
  final atual = StringBuffer();
  var dentro = false;

  for (var i = 0; i < linha.length; i++) {
    final c = linha[i];
    if (c == '"') {
      // `""` dentro de campo entre aspas e uma aspa literal.
      if (dentro && i + 1 < linha.length && linha[i + 1] == '"') {
        atual.write('"');
        i++;
      } else {
        dentro = !dentro;
      }
      continue;
    }
    if (!dentro && c == separador) {
      campos.add(atual.toString().trim());
      atual.clear();
      continue;
    }
    atual.write(c);
  }
  campos.add(atual.toString().trim());
  return campos;
}

/// Tira acento e caixa para comparar nome de coluna.
String _semAcento(String texto) {
  const de = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const para = 'aaaaaeeeeiiiiooooouuuucn';
  final sb = StringBuffer();
  for (final c in texto.toLowerCase().trim().split('')) {
    final i = de.indexOf(c);
    sb.write(i >= 0 ? para[i] : c);
  }
  return sb.toString();
}

const List<String> _nomesData = ['data', 'date', 'dt'];
const List<String> _nomesValor = [
  'valor',
  'amount',
  'montante',
  'quantia',
  'vlr',
];
const List<String> _nomesDescricao = [
  'descricao',
  'historico',
  'lancamento',
  'detalhe',
  'title',
  'memo',
  'estabelecimento',
  'description',
  'movimentacao',
];

/// Colunas cujo nome diz "identificador unico desta transacao".
///
/// A lista e curta de proposito. `documento` e `docto` ficam fora mesmo
/// parecendo servir: banco reusa numero de documento entre movimentos, e um id
/// repetido faria a segunda importacao jogar fora movimento novo achando que
/// ja tinha visto.
const List<String> _nomesId = ['identificador', 'fitid', 'id da transacao'];

_Mapa? _acharCabecalho(List<List<String>> tabela) {
  final limite =
      tabela.length < _linhasParaAcharCabecalho
          ? tabela.length
          : _linhasParaAcharCabecalho;

  for (var i = 0; i < limite; i++) {
    final linha = tabela[i];
    // Linha que ja tem data e dado, nao cabecalho.
    if (linha.any((c) => lerDataExtrato(c) != null)) continue;

    int? data;
    int? valor;
    int? descricao;
    int? id;

    for (var c = 0; c < linha.length; c++) {
      final nome = _semAcento(linha[c]);
      if (nome.isEmpty) continue;

      if (data == null && _nomesData.any((n) => nome.contains(n))) {
        data = c;
        continue;
      }
      // Saldo e o acumulado da conta, nao o valor do movimento: importar saldo
      // criaria um lancamento do tamanho da conta inteira.
      if (valor == null &&
          !nome.contains('saldo') &&
          _nomesValor.any((n) => nome.contains(n))) {
        valor = c;
        continue;
      }
      if (descricao == null && _nomesDescricao.any((n) => nome.contains(n))) {
        descricao = c;
        continue;
      }
      if (id == null && _nomesId.any((n) => nome.contains(n))) {
        id = c;
      }
    }

    final mapa = _Mapa(
      linha: i,
      data: data,
      valor: valor,
      descricao: descricao,
      id: id,
    );
    if (mapa.utilizavel) return mapa;
  }
  return null;
}

MovimentoImportado? _lerLinha(List<String> campos, _Mapa? mapa) {
  String celula(int? i) =>
      (i != null && i >= 0 && i < campos.length) ? campos[i] : '';

  DateTime? data;
  double? valor;
  String descricao;
  String? id;

  if (mapa != null && mapa.utilizavel) {
    data = lerDataExtrato(celula(mapa.data));
    valor = lerValorMonetario(celula(mapa.valor));
    descricao = celula(mapa.descricao);
    id = _idValido(celula(mapa.id));
  } else {
    final lido = _lerSemCabecalho(campos);
    if (lido == null) return null;
    data = lido.data;
    valor = lido.valor;
    descricao = lido.descricao;
    id = null;
  }

  if (data == null || valor == null) return null;
  // Valor zero e linha de controle (saldo, abertura, ajuste), nao movimento.
  if (valor == 0) return null;
  if (_ehLinhaDeSaldo(descricao)) return null;

  return MovimentoImportado(
    data: data,
    descricao:
        descricao.trim().isEmpty
            ? 'Movimento importado'
            : descricao.replaceAll(RegExp(r'\s+'), ' ').trim(),
    valor: valor.abs(),
    tipo:
        valor < 0
            ? TipoMovimentoImportado.saida
            : TipoMovimentoImportado.entrada,
    idBanco: id,
  );
}

class _LinhaLida {
  final DateTime data;
  final double valor;
  final String descricao;
  const _LinhaLida(this.data, this.valor, this.descricao);
}

/// Le a linha pelo conteudo das celulas, sem cabecalho para consultar.
///
/// O valor e escolhido entre as celulas numericas preferindo a que **tem
/// centavos**: sem cabecalho, o risco real e confundir o valor com numero de
/// documento ou com saldo, e numero de documento nao tem casa decimal. Entre
/// duas com centavos ganha a primeira, porque no extrato brasileiro o valor
/// vem antes do saldo.
_LinhaLida? _lerSemCabecalho(List<String> campos) {
  var iData = -1;
  DateTime? data;
  for (var i = 0; i < campos.length; i++) {
    final d = lerDataExtrato(campos[i]);
    if (d != null) {
      data = d;
      iData = i;
      break;
    }
  }
  if (data == null) return null;

  var iValor = -1;
  double? valor;
  for (var i = 0; i < campos.length; i++) {
    if (i == iData) continue;
    final v = lerValorMonetario(campos[i]);
    if (v == null || v == 0) continue;
    final temCentavos = RegExp(r'[,.]\d{2}\b').hasMatch(campos[i]);
    if (temCentavos) {
      valor = v;
      iValor = i;
      break;
    }
    // Guarda o primeiro numero inteiro como ultimo recurso: ha banco que
    // exporta valor redondo sem centavos.
    if (valor == null) {
      valor = v;
      iValor = i;
    }
  }
  if (valor == null) return null;

  var descricao = '';
  for (var i = 0; i < campos.length; i++) {
    if (i == iData || i == iValor) continue;
    final texto = campos[i].trim();
    // Pelo menos duas letras: evita pegar sigla de agencia ou coluna de `D`/`C`
    // como se fosse a descricao do movimento.
    if (RegExp(r'[A-Za-zÀ-ÿ].*[A-Za-zÀ-ÿ]').hasMatch(texto) &&
        texto.length > descricao.length) {
      descricao = texto;
    }
  }

  return _LinhaLida(data, valor, descricao);
}

String? _idValido(String bruto) {
  final id = bruto.trim();
  if (id.isEmpty) return null;
  if (id.replaceAll(RegExp(r'[0\s-]'), '').isEmpty) return null;
  return id;
}

/// Linha de saldo nao e movimento: e o retrato da conta num instante.
///
/// Importa-la criaria um lancamento do tamanho de todo o dinheiro da conta.
/// Exige a palavra inteira para nao derrubar uma descricao legitima que por
/// acaso a contenha dentro de outra palavra.
bool _ehLinhaDeSaldo(String descricao) {
  final texto = _semAcento(descricao);
  if (texto.isEmpty) return false;
  return RegExp(
    r'\b(saldo|s\s*a\s*l\s*d\s*o)\b',
  ).hasMatch(texto);
}

/// Le uma data de extrato nos formatos que os bancos brasileiros exportam.
///
/// Dia primeiro quando o separador e `/` ou `.`, e tambem em `dd-MM-yyyy`;
/// ano primeiro so quando o campo comeca com quatro digitos (`yyyy-MM-dd`, que
/// e o que o Nubank exporta). Nao ha como desfazer a ambiguidade de
/// `01/02/2024` sem saber o banco, e no Brasil isso e 1 de fevereiro.
///
/// Devolve nulo para qualquer coisa que nao seja data -- e esse nulo que
/// separa linha de dado de cabecalho, titulo e rodape.
DateTime? lerDataExtrato(String bruto) {
  final texto = bruto.trim();
  if (texto.isEmpty) return null;

  final iso = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(texto);
  if (iso != null) {
    return _montar(
      int.parse(iso.group(1)!),
      int.parse(iso.group(2)!),
      int.parse(iso.group(3)!),
    );
  }

  final br = RegExp(
    r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})',
  ).firstMatch(texto);
  if (br == null) return null;

  var ano = int.parse(br.group(3)!);
  // Ano de dois digitos: `24` e 2024. O app nao tem extrato do seculo passado,
  // e `1924` seria um lancamento que nenhuma tela sabe mostrar.
  if (ano < 100) ano += 2000;

  return _montar(ano, int.parse(br.group(2)!), int.parse(br.group(1)!));
}

/// Recusa data impossivel em vez de deixar o `DateTime` normalizar.
///
/// Sem isto, `31/02/2024` viraria 2 de marco e o movimento apareceria num mes
/// em que ele nao existiu -- e, pior, a linha passaria por dado valido.
DateTime? _montar(int ano, int mes, int dia) {
  if (ano < 1900 || ano > 2200) return null;
  if (mes < 1 || mes > 12) return null;
  if (dia < 1 || dia > 31) return null;
  final data = diaAoMeioDia(ano, mes, dia);
  if (data.month != mes || data.day != dia) return null;
  return data;
}
