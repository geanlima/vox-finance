/// O que foi lido de um extrato bancario ou de uma fatura de cartao, antes de
/// o banco de dados existir na historia.
///
/// Fica separado de tela e de SQLite de proposito: ler arquivo de banco e a
/// peca que mais erra -- cada banco escreve o seu jeito, e muitos escrevem
/// torto -- e e a unica que da para testar sem aparelho e sem banco aberto.
library;

/// Para que lado o dinheiro andou na linha lida.
enum TipoMovimentoImportado {
  /// Dinheiro entrou: salario, estorno, transferencia recebida.
  entrada,

  /// Dinheiro saiu: compra, tarifa, pagamento.
  saida,
}

/// Uma linha de extrato ja entendida.
class MovimentoImportado {
  /// Dia do movimento, normalizado ao meio-dia.
  ///
  /// O projeto inteiro guarda data de lancamento ao meio-dia (ver
  /// `Lancamento`), para que arredondamento de fuso nao vire o dia. Quem le
  /// arquivo entrega no mesmo formato, senao a conciliacao compararia uma data
  /// de meia-noite com uma de meio-dia e erraria por horas.
  final DateTime data;

  /// Descricao como o banco mandou, so limpa de espaco sobrando.
  ///
  /// Nao e normalizada aqui: o usuario precisa reconhecer na tela de
  /// conferencia o que veio do banco. Quem normaliza e a conciliacao, e so
  /// para comparar.
  final String descricao;

  /// Valor em reais, **sempre positivo**.
  ///
  /// O sinal do arquivo virou [tipo]. Guardar modulo e direcao em campos
  /// separados e o que o banco do app faz (`valor` + `tipo_movimento`), e
  /// manter os dois iguais evita converter sinal em dois lugares.
  final double valor;

  final TipoMovimentoImportado tipo;

  /// Identificador que o banco deu a este movimento (FITID no OFX).
  ///
  /// Nulo quando o arquivo nao traz nenhum -- CSV raramente traz. E o que
  /// permite reimportar o mesmo arquivo sem duplicar nada; sem ele a
  /// conciliacao so tem valor, data e descricao para se defender.
  final String? idBanco;

  const MovimentoImportado({
    required this.data,
    required this.descricao,
    required this.valor,
    required this.tipo,
    this.idBanco,
  });

  bool get ehSaida => tipo == TipoMovimentoImportado.saida;

  /// O valor com o sinal de volta, para exibir.
  double get valorComSinal => ehSaida ? -valor : valor;

  @override
  String toString() =>
      'MovimentoImportado(${data.toIso8601String().substring(0, 10)}, '
      '$descricao, ${valorComSinal.toStringAsFixed(2)}, $idBanco)';

  @override
  bool operator ==(Object other) =>
      other is MovimentoImportado &&
      other.data == data &&
      other.descricao == descricao &&
      other.valor == valor &&
      other.tipo == tipo &&
      other.idBanco == idBanco;

  @override
  int get hashCode => Object.hash(data, descricao, valor, tipo, idBanco);
}

/// Normaliza a data para o meio-dia, como o resto do app faz.
DateTime diaAoMeioDia(int ano, int mes, int dia) =>
    DateTime(ano, mes, dia, 12);

/// Le um numero escrito como brasileiro ou como americano.
///
/// Os dois convivem no mesmo recurso: OFX manda `-123.45` (ponto decimal, pelo
/// padrao) e CSV de banco brasileiro manda `-1.234,56` (virgula decimal, ponto
/// de milhar). Em vez de dois leitores que divergem com o tempo, a regra e
/// uma: **o ultimo separador que aparece e o decimal**, e o que vem antes e
/// milhar. Isso acerta `1.234,56`, `1,234.56`, `123,45` e `123.45`, e e a
/// unica leitura possivel sem saber de que banco veio o arquivo.
///
/// Devolve nulo quando nao ha numero nenhum ali -- cabecalho, linha de saldo,
/// celula vazia.
double? lerValorMonetario(String bruto) {
  var texto = bruto.trim();
  if (texto.isEmpty) return null;

  // Parenteses como sinal negativo aparecem em extrato exportado de planilha.
  var negativo = false;
  if (texto.startsWith('(') && texto.endsWith(')')) {
    negativo = true;
    texto = texto.substring(1, texto.length - 1).trim();
  }

  // Fora digito, sinal e separador decimal nada importa: `R$`, espaco fino,
  // `BRL` e a letra `D`/`C` de debito/credito que alguns bancos colam no fim.
  final credito = RegExp(r'\bC\b\s*$').hasMatch(texto.toUpperCase());
  final debito = RegExp(r'\bD\b\s*$').hasMatch(texto.toUpperCase());

  texto = texto.replaceAll(RegExp(r'[^0-9,.\-+]'), '');
  if (texto.isEmpty) return null;

  if (texto.startsWith('-')) {
    negativo = !negativo;
    texto = texto.substring(1);
  } else if (texto.startsWith('+')) {
    texto = texto.substring(1);
  }
  // Sinal no fim (`123.45-`) existe em arquivo de mainframe.
  if (texto.endsWith('-')) {
    negativo = !negativo;
    texto = texto.substring(0, texto.length - 1);
  }
  if (texto.isEmpty) return null;

  final ultimaVirgula = texto.lastIndexOf(',');
  final ultimoPonto = texto.lastIndexOf('.');
  final decimal = ultimaVirgula > ultimoPonto ? ultimaVirgula : ultimoPonto;

  String inteiro;
  String fracao;
  if (decimal < 0) {
    inteiro = texto;
    fracao = '';
  } else {
    inteiro = texto.substring(0, decimal);
    fracao = texto.substring(decimal + 1);
    // Tres casas depois do separador querem dizer milhar, nao centavo:
    // `1.234` e mil duzentos e trinta e quatro, nao um real e vinte e tres.
    if (fracao.length == 3 && !inteiro.contains(RegExp(r'[,.]'))) {
      inteiro = '$inteiro$fracao';
      fracao = '';
    }
  }

  inteiro = inteiro.replaceAll(RegExp(r'[,.]'), '');
  if (inteiro.isEmpty && fracao.isEmpty) return null;

  final numero = double.tryParse('${inteiro.isEmpty ? '0' : inteiro}.'
      '${fracao.isEmpty ? '0' : fracao}');
  if (numero == null) return null;

  if (debito && !credito && numero > 0) return -numero;
  return negativo ? -numero : numero;
}
