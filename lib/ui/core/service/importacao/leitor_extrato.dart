/// Porta de entrada da leitura de arquivo: escolhe o leitor e corrige o que
/// so da para corrigir sabendo se o arquivo e extrato de conta ou fatura de
/// cartao.
library;

import 'package:vox_finance/ui/core/service/importacao/csv_extrato_parser.dart';
import 'package:vox_finance/ui/core/service/importacao/movimento_importado.dart';
import 'package:vox_finance/ui/core/service/importacao/ofx_parser.dart';


/// Formato reconhecido pelo nome do arquivo.
enum FormatoExtrato { ofx, csv }

/// Qual leitor serve para este nome de arquivo.
///
/// Nulo quando a extensao nao e nenhuma das duas. O OFX tambem aparece como
/// `.qfx` (o nome que o Quicken usa) e os bancos brasileiros exportam com essa
/// extensao sem avisar que o conteudo e o mesmo.
FormatoExtrato? formatoPorNome(String nomeArquivo) {
  final nome = nomeArquivo.toLowerCase().trim();
  if (nome.endsWith('.ofx') || nome.endsWith('.qfx')) return FormatoExtrato.ofx;
  if (nome.endsWith('.csv') || nome.endsWith('.txt')) return FormatoExtrato.csv;
  return null;
}

/// Le o conteudo com o leitor que serve para [nomeArquivo].
///
/// Quando a extensao nao diz nada, tenta OFX primeiro e CSV depois: a marca do
/// OFX no conteudo e inconfundivel, enquanto quase todo texto passa por um CSV
/// de uma coluna.
List<MovimentoImportado> lerExtrato(String nomeArquivo, String conteudo) {
  final formato = formatoPorNome(nomeArquivo);
  if (formato == FormatoExtrato.ofx) return lerOfx(conteudo);
  if (formato == FormatoExtrato.csv) return lerCsvExtrato(conteudo);

  if (conteudo.toUpperCase().contains('<STMTTRN')) return lerOfx(conteudo);
  return lerCsvExtrato(conteudo);
}

/// Conserta a direcao dos movimentos de uma fatura de cartao.
///
/// **O problema.** Num extrato de conta o sinal e claro: negativo saiu. Numa
/// fatura de cartao varios bancos escrevem a compra como **positiva** -- a
/// fatura e uma lista de coisas que voce deve, e o sinal seria redundante.
/// Lido ao pe da letra, um mes de compras entraria no app como um mes de
/// receitas, e o usuario veria o saldo subir ao importar a fatura.
///
/// **A regra.** Se nenhuma linha e negativa, o arquivo nao usa sinal, e numa
/// fatura isso quer dizer que tudo e gasto. Havendo pelo menos uma negativa, o
/// arquivo usa sinal de verdade (negativo e estorno ou pagamento da fatura) e
/// nada e mexido.
///
/// So vale para destino cartao, e por isso e uma funcao separada em vez de
/// estar dentro do leitor: o leitor nao tem como saber para onde o arquivo vai.
List<MovimentoImportado> interpretarComoFatura(
  List<MovimentoImportado> movimentos,
) {
  if (movimentos.isEmpty) return movimentos;

  final usaSinal = movimentos.any((m) => m.ehSaida);
  if (usaSinal) return movimentos;

  return [
    for (final m in movimentos)
      MovimentoImportado(
        data: m.data,
        descricao: m.descricao,
        valor: m.valor,
        tipo: TipoMovimentoImportado.saida,
        idBanco: m.idBanco,
      ),
  ];
}
