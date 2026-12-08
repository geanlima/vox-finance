/// Le um extrato ou fatura em OFX e devolve os movimentos.
///
/// **Por que nao usar um parser de XML.** OFX 1.x e SGML, nao XML: as tags de
/// folha nao fecham (`<TRNAMT>-50.00` e uma linha inteira e valida), o
/// cabecalho antes de `<OFX>` e `CHAVE:VALOR` solto, e `&` aparece cru no meio
/// de descricao. Qualquer parser estrito recusa o arquivo na primeira linha.
/// OFX 2.x e XML de verdade, e os bancos brasileiros exportam tanto um quanto
/// o outro -- as vezes com cabecalho de 1.x e corpo fechado de 2.x.
///
/// O leitor abaixo trata os dois da mesma forma: varre pares `<TAG>valor`, e a
/// tag de fechamento e so um par de valor vazio. Nada depende de aninhamento
/// correto, o que e o ponto -- extrato de banco vem torto e o app nao pode
/// quebrar por causa disso.
library;

import 'package:vox_finance/ui/core/service/importacao/movimento_importado.dart';


/// As tags que interessam dentro de uma transacao.
const String _tagTransacao = 'STMTTRN';
const String _tagData = 'DTPOSTED';
const String _tagValor = 'TRNAMT';
const String _tagMemo = 'MEMO';
const String _tagNome = 'NAME';
const String _tagId = 'FITID';
const String _tagTipo = 'TRNTYPE';

/// Um par `<TAG>valor` lido do arquivo.
class _Par {
  final String tag;
  final String valor;
  const _Par(this.tag, this.valor);

  bool get ehFechamento => tag.startsWith('/');
  String get tagAberta => ehFechamento ? tag.substring(1) : tag;
}

/// Quebra o arquivo em pares `<TAG>valor`, na ordem.
///
/// `[^>]*` em vez de `[^>\s]*` porque tag de OFX real aparece com atributo
/// (`<OFX VERSION="211">`) e com espaco sobrando. O que vem antes do primeiro
/// `<` -- o cabecalho `OFXHEADER:100` -- simplesmente nao casa, e e ignorado
/// sem precisar de regra propria.
final RegExp _regexPar = RegExp(r'<([^<>]+)>([^<]*)');

List<_Par> _pares(String conteudo) {
  final pares = <_Par>[];
  for (final m in _regexPar.allMatches(conteudo)) {
    final tag = m.group(1)!.trim();
    if (tag.isEmpty) continue;
    // Atributo de tag XML (`OFX VERSION="211"`) nao faz parte do nome.
    final nome = tag.split(RegExp(r'\s')).first.toUpperCase();
    if (nome.isEmpty) continue;
    pares.add(_Par(nome, _desescapar(m.group(2)!.trim())));
  }
  return pares;
}

/// Desfaz as entidades que aparecem em OFX de banco.
///
/// `&amp;` e obrigatorio pelo padrao e aparece sempre em nome de
/// estabelecimento; os outros sao os que os bancos usam na pratica. `&amp;`
/// sai por ultimo para nao reinterpretar o que acabou de ser desescapado.
String _desescapar(String texto) {
  if (!texto.contains('&')) return texto;
  return texto
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&');
}

/// Le a data de um campo OFX de data.
///
/// O formato e `YYYYMMDD[HHMMSS[.XXX]][[-3:GMT]]`. Fica tudo descartado menos
/// o dia: o movimento e do dia, e o horario que o banco manda e o do
/// processamento dele, nao o da compra -- usar esse horario so faria a
/// conciliacao comparar horas que nao significam nada.
DateTime? lerDataOfx(String bruto) {
  final digitos = RegExp(r'\d+').firstMatch(bruto.trim())?.group(0);
  if (digitos == null || digitos.length < 8) return null;

  final ano = int.tryParse(digitos.substring(0, 4));
  final mes = int.tryParse(digitos.substring(4, 6));
  final dia = int.tryParse(digitos.substring(6, 8));
  if (ano == null || mes == null || dia == null) return null;

  // Data impossivel e arquivo corrompido, nao data a adivinhar: o `DateTime`
  // do Dart aceitaria mes 13 e devolveria janeiro do ano seguinte, o que
  // colocaria o movimento num mes em que ele nao existe.
  if (ano < 1900 || ano > 2200) return null;
  if (mes < 1 || mes > 12) return null;
  if (dia < 1 || dia > 31) return null;
  final data = diaAoMeioDia(ano, mes, dia);
  if (data.month != mes || data.day != dia) return null;

  return data;
}

/// Le o valor de um `TRNAMT`.
///
/// Pelo padrao o separador decimal e o ponto, e e assim que quase todo banco
/// escreve -- por isso a forma do padrao e tratada direto. A queda para
/// [lerValorMonetario] existe porque ha exportador brasileiro que manda
/// `-1.234,56` dentro de OFX; ali vale a regra do ultimo separador.
double? lerValorOfx(String bruto) {
  final texto = bruto.trim();
  if (texto.isEmpty) return null;
  if (RegExp(r'^[-+]?\d+(\.\d+)?$').hasMatch(texto)) {
    return double.tryParse(texto);
  }
  return lerValorMonetario(texto);
}

/// Transforma o conteudo de um arquivo OFX na lista de movimentos.
///
/// Devolve lista vazia quando nao ha transacao reconhecivel -- arquivo de
/// outro formato, download que veio pela metade, extrato sem movimento no
/// periodo. Linha sem data ou sem valor e descartada em silencio: ela nao
/// pode virar lancamento, e parar a importacao inteira por causa de uma linha
/// torta faria o usuario perder as outras trinta que estavam boas.
List<MovimentoImportado> lerOfx(String conteudo) {
  if (conteudo.trim().isEmpty) return const [];

  final movimentos = <MovimentoImportado>[];
  Map<String, String>? atual;

  void fechar() {
    final campos = atual;
    atual = null;
    if (campos == null) return;

    final data = lerDataOfx(campos[_tagData] ?? '');
    final valor = lerValorOfx(campos[_tagValor] ?? '');
    if (data == null || valor == null) return;

    // Movimento de valor zero nao e gasto nem receita: e linha de controle
    // (abertura de conta, ajuste) e so atrapalharia a conferencia.
    if (valor == 0) return;

    movimentos.add(
      MovimentoImportado(
        data: data,
        descricao: _descricao(campos),
        valor: valor.abs(),
        // O sinal do arquivo manda, e nao o `TRNTYPE`: ha banco que escreve
        // `DEBIT` em estorno de tarifa, que entra dinheiro. O numero nunca
        // mente sobre a direcao.
        tipo:
            valor < 0
                ? TipoMovimentoImportado.saida
                : TipoMovimentoImportado.entrada,
        idBanco: _idBanco(campos),
      ),
    );
  }

  for (final par in _pares(conteudo)) {
    if (par.tagAberta == _tagTransacao) {
      // Tanto `</STMTTRN>` quanto um `<STMTTRN>` novo encerram a anterior: num
      // arquivo truncado o fechamento pode nunca chegar.
      fechar();
      if (!par.ehFechamento) atual = <String, String>{};
      continue;
    }

    if (atual == null || par.ehFechamento || par.valor.isEmpty) continue;

    // O primeiro valor de cada tag vence. Dentro de uma transacao as tags nao
    // repetem; quando repetem, e arquivo torto, e a primeira leitura e a que
    // tem chance de estar certa.
    atual!.putIfAbsent(par.tag, () => par.valor);
  }

  // Arquivo cortado no meio da ultima transacao ainda rende o que ja foi lido.
  fechar();

  return movimentos;
}

/// Monta a descricao a partir do que o banco mandou.
///
/// `MEMO` vem primeiro porque e onde o banco brasileiro escreve o que
/// aconteceu ("COMPRA CARTAO 1234 PADARIA SAO JOAO"); `NAME` costuma ser so a
/// contraparte, e as vezes vem vazio. Os dois juntam quando dizem coisas
/// diferentes, porque um e o estabelecimento e o outro o tipo da operacao, e
/// jogar um fora perde informacao que o usuario usa para reconhecer a linha.
String _descricao(Map<String, String> campos) {
  final memo = campos[_tagMemo]?.trim() ?? '';
  final nome = campos[_tagNome]?.trim() ?? '';

  if (memo.isEmpty && nome.isEmpty) {
    return campos[_tagTipo]?.trim().isNotEmpty == true
        ? campos[_tagTipo]!.trim()
        : 'Movimento importado';
  }
  if (memo.isEmpty) return _espacoUnico(nome);
  if (nome.isEmpty) return _espacoUnico(memo);

  final a = _espacoUnico(memo);
  final b = _espacoUnico(nome);
  if (a.toLowerCase().contains(b.toLowerCase())) return a;
  if (b.toLowerCase().contains(a.toLowerCase())) return b;
  return '$a - $b';
}

String? _idBanco(Map<String, String> campos) {
  final id = campos[_tagId]?.trim();
  if (id == null || id.isEmpty) return null;
  // Ha banco que preenche o FITID com zeros ou com um literal quando nao tem
  // identificador de verdade. Aceitar isso faria todos os movimentos do
  // arquivo parecerem o mesmo movimento, e a segunda importacao descartaria
  // tudo como ja importado.
  final semZeros = id.replaceAll(RegExp(r'[0\s]'), '');
  if (semZeros.isEmpty) return null;
  if (id.toUpperCase() == 'NULL' || id.toUpperCase() == 'NONE') return null;
  return id;
}

String _espacoUnico(String texto) =>
    texto.replaceAll(RegExp(r'\s+'), ' ').trim();
