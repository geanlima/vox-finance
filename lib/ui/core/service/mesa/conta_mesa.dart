import 'package:vox_finance/ui/data/models/consumo_item.dart';

/// A conta de uma mesa, fechada em números.
///
/// É um resultado, não um estado: nada aqui é guardado no banco. O banco
/// guarda os itens, quantas pessoas e a taxa; o resto se recalcula sempre, o
/// que evita o problema clássico de total salvo que discorda dos itens depois
/// de alguém corrigir uma quantidade.
class ContaDaMesa {
  /// A soma dos itens consumidos, sem taxa.
  final double subtotal;

  /// Quanto a taxa de serviço acrescenta, em reais.
  final double servico;

  /// O que a mesa deve: [subtotal] mais [servico].
  final double total;

  /// Por quantas pessoas a conta vai ser dividida.
  final int pessoas;

  /// Quanto cabe a cada pessoa.
  ///
  /// Arredondado ao centavo. Com divisão que não fecha — R$ 100,00 entre 3 —
  /// a soma das partes fica alguns centavos abaixo do [total]. É de propósito:
  /// o número que o usuário precisa é "quanto eu pago", e cobrar um centavo a
  /// mais de cada um para fechar a conta no papel seria pior que a diferença.
  final double porPessoa;

  const ContaDaMesa({
    required this.subtotal,
    required this.servico,
    required this.total,
    required this.pessoas,
    required this.porPessoa,
  });

  /// A conta vai ser rachada?
  bool get dividida => pessoas > 1;

  /// A mesa tem taxa de serviço?
  bool get temServico => servico > 0;
}

/// Fecha a conta de uma mesa a partir do que foi consumido.
///
/// [taxaServico] é percentual (10 para os 10% que a barraca cobra), não
/// fração: é assim que está escrito no cardápio, e traduzir na entrada é um
/// erro a menos na hora de digitar.
ContaDaMesa calcularConta(
  Iterable<ConsumoItem> itens, {
  double taxaServico = 0,
  int pessoas = 1,
}) {
  final subtotal = _centavos(
    itens.fold<double>(0, (soma, item) => soma + item.total),
  );

  // Taxa negativa não existe, e pessoa zero quebraria a divisão. Corrigir aqui
  // em vez de confiar na tela: esta função também roda em cima de linha vinda
  // do sync, que pode ter sido escrita por uma versão mais nova do app.
  final taxa = taxaServico > 0 ? taxaServico : 0.0;
  final cabecas = pessoas > 1 ? pessoas : 1;

  final servico = _centavos(subtotal * taxa / 100);
  final total = _centavos(subtotal + servico);

  return ContaDaMesa(
    subtotal: subtotal,
    servico: servico,
    total: total,
    pessoas: cabecas,
    porPessoa: _centavos(total / cabecas),
  );
}

/// Arredonda ao centavo.
///
/// Sem isso, 0,1 + 0,2 em ponto flutuante vira 0,30000000000000004 e aparece
/// na tela como R$ 0,30 mas soma errado três passos depois. Arredondar em cada
/// etapa mantém o que o usuário lê e o que o app calcula na mesma conta.
double _centavos(double valor) => (valor * 100).roundToDouble() / 100;
