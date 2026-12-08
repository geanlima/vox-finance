import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/enum/categoria.dart';
import 'package:vox_finance/ui/data/models/categoria_personalizada.dart';
import 'package:vox_finance/ui/data/models/lancamento.dart';
import 'package:vox_finance/ui/data/modules/categorias/categoria_personalizada_repository.dart';
import 'package:vox_finance/ui/data/modules/lancamentos/lancamento_repository.dart';

/// Uma fatia do donut: uma categoria e o quanto ela pesou no mes.
class FatiaResumo {
  FatiaResumo({required this.label, required this.total, this.cor});

  final String label;
  double total;
  Color? cor;
}

/// O que o card mostra, sem nada de tela: da para conferir a conta em teste.
class ResumoMes {
  const ResumoMes({
    required this.despesas,
    required this.parcelas,
    required this.avulsos,
    required this.fatias,
  });

  const ResumoMes.vazio()
      : despesas = 0,
        parcelas = 0,
        avulsos = 0,
        fatias = const [];

  /// Tudo que foi gasto no mes, que e a soma das fatias.
  final double despesas;

  /// O que caiu este mes vindo de compra parcelada.
  ///
  /// E a parcela do mes, nao o valor da compra inteira: cada parcela e uma
  /// linha propria em `lancamentos`, com a data dela. Somar a compra toda
  /// aqui faria o indicador estourar o total do mes.
  final double parcelas;

  /// O que foi lancado e pago no mes sem ser parcela de nada.
  final double avulsos;

  /// Categorias em ordem decrescente de gasto.
  final List<FatiaResumo> fatias;

  bool get semDespesas => despesas <= 0;

  /// Quanto [fatia] representa do mes, de 0 a 100.
  double percentual(FatiaResumo fatia) {
    if (despesas <= 0) return 0;
    return fatia.total / despesas * 100;
  }
}

/// A mesma paleta do grafico de pizza, para a fatia de Alimentacao nao ser
/// verde aqui e azul na outra tela.
const List<Color> kPaletaResumo = [
  Color(0xFF4CAF50),
  Color(0xFF2196F3),
  Color(0xFFFFC107),
  Color(0xFFF44336),
  Color(0xFF9C27B0),
  Color(0xFF009688),
  Color(0xFFFF9800),
  Color(0xFF3F51B5),
  Color(0xFF795548),
  Color(0xFFE91E63),
  Color(0xFF607D8B),
  Color(0xFF8BC34A),
  Color(0xFF673AB7),
];

/// O nome do balde que junta as categorias menores.
///
/// Nao e "Outros" de proposito: o enum `Categoria` ja tem uma categoria com
/// esse nome exato, e as duas apareciam juntas na legenda -- "Outros 7%" logo
/// ao lado de "Outros 4%", sem jeito de saber qual era qual.
const String kLabelDemais = 'Demais categorias';

/// Quantas categorias ganham fatia propria antes de cairem no balde.
///
/// Seis fatias ja e o limite do legivel num donut deste tamanho; acima disso
/// as menores viram riscos e a legenda nao cabe no card.
const int _maxFatias = 5;

/// Monta o resumo do mes de [referencia].
///
/// As regras sao as mesmas do grafico de pizza aberto pela primeira vez --
/// so pagos, sem pagamento de fatura -- de proposito: um numero diferente aqui
/// e na outra tela custaria mais confianca do que o card ganha de utilidade.
///
/// Nao gera pendencia de despesa fixa (o que o grafico faz com
/// `gerarPendenciasDoMes`): um card da Home nao pode criar linha no banco so
/// porque alguem abriu o app -- com o sync ligado, isso ainda subiria para a
/// API sem ninguem ter lancado nada.
Future<ResumoMes> carregarResumoMes(
  DateTime referencia, {
  LancamentoRepository? lancamentos,
  CategoriaPersonalizadaRepository? categorias,
}) async {
  final repoLanc = lancamentos ?? LancamentoRepository();
  final repoCat = categorias ?? CategoriaPersonalizadaRepository();

  final inicio = DateTime(referencia.year, referencia.month, 1);
  final fim = DateTime(referencia.year, referencia.month + 1, 0, 23, 59, 59);

  final despesas = await repoLanc.getDespesasByPeriodo(inicio, fim);

  final List<CategoriaPersonalizada> personalizadas;
  try {
    personalizadas = await repoCat.listarTodas();
  } catch (_) {
    // Banco antigo sem a tabela: o resumo cai no enum de categoria e segue.
    return agruparResumoMes(despesas, const {});
  }

  final porId = <int, CategoriaPersonalizada>{
    for (final c in personalizadas)
      if (c.id != null) c.id!: c,
  };

  return agruparResumoMes(despesas, porId);
}

/// A conta do card, separada do banco para dar para conferir em teste.
@visibleForTesting
ResumoMes agruparResumoMes(
  List<Lancamento> despesas,
  Map<int, CategoriaPersonalizada> porId,
) {
  final gastos = despesas.where((l) => l.pago && !l.pagamentoFatura);

  var totalParcelas = 0.0;
  var totalAvulsos = 0.0;

  final mapa = <String, FatiaResumo>{};
  for (final l in gastos) {
    if (ehParcela(l)) {
      totalParcelas += l.valor;
    } else {
      totalAvulsos += l.valor;
    }

    final pers = porId[l.idCategoriaPersonalizada];
    final label = pers?.nome ?? CategoriaService.toName(l.categoria);

    final atual = mapa[label];
    if (atual == null) {
      mapa[label] = FatiaResumo(label: label, total: l.valor, cor: pers?.cor);
    } else {
      atual.total += l.valor;
      atual.cor ??= pers?.cor;
    }
  }

  final fatias = mapa.values.toList()
    ..sort((a, b) => b.total.compareTo(a.total));

  // A paleta entra aqui, depois da ordenacao: assim a maior categoria fica
  // sempre com a primeira cor e o card nao troca de cores a cada lancamento.
  for (var i = 0; i < fatias.length; i++) {
    fatias[i].cor ??= kPaletaResumo[i % kPaletaResumo.length];
  }

  if (fatias.length > _maxFatias) {
    final sobra = fatias.skip(_maxFatias);
    final demais = FatiaResumo(
      label: kLabelDemais,
      total: sobra.fold<double>(0, (a, f) => a + f.total),
      cor: const Color(0xFF9E9E9E),
    );
    fatias
      ..removeRange(_maxFatias, fatias.length)
      ..add(demais);
  }

  return ResumoMes(
    // Soma das duas parcelas da conta, e nao um terceiro fold: assim o
    // indicador de total nunca discorda das duas linhas acima dele.
    despesas: totalParcelas + totalAvulsos,
    parcelas: totalParcelas,
    avulsos: totalAvulsos,
    fatias: fatias,
  );
}

/// Se a linha e parcela de uma compra parcelada.
///
/// `parcelaTotal > 1` e o criterio que o proprio repositorio usa para decidir
/// se um lancamento pertence a um grupo de parcelas. O `grupoParcelas` entra
/// como rede: linha antiga pode ter o grupo preenchido e o total nao.
@visibleForTesting
bool ehParcela(Lancamento l) {
  if ((l.parcelaTotal ?? 0) > 1) return true;
  return (l.grupoParcelas?.trim().isNotEmpty ?? false);
}

/// O gasto do mes por categoria, em donut, na Home.
///
/// So o grafico: passar o mouse (ou tocar) numa fatia mostra a categoria, o
/// valor e o percentual no meio do donut.
///
/// Carrega os proprios dados. O card e remontado a cada `_load` da Home
/// (durante o load a lista nem e construida), entao nao precisa de um gatilho
/// de recarga vindo de fora.
class ResumoMesCard extends StatefulWidget {
  const ResumoMesCard({super.key, this.onTap});

  /// Para onde o toque no cabecalho leva. A Home passa o grafico completo.
  final VoidCallback? onTap;

  @override
  State<ResumoMesCard> createState() => _ResumoMesCardState();
}

class _ResumoMesCardState extends State<ResumoMesCard> {
  final _moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');

  ResumoMes? _dados;
  bool _carregando = true;
  bool _falhou = false;

  /// Fatia sob o dedo ou sob o mouse agora. -1 = nenhuma.
  int _tocado = -1;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final dados = await carregarResumoMes(DateTime.now());
      if (!mounted) return;
      setState(() {
        _dados = dados;
        _carregando = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _carregando = false;
        _falhou = true;
      });
    }
  }

  Future<void> _recarregar() async {
    setState(() {
      _carregando = true;
      _falhou = false;
    });
    await _carregar();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cabecalho(context),
            const SizedBox(height: 12),
            _corpo(context),
          ],
        ),
      ),
    );
  }

  /// So o cabecalho abre o grafico completo.
  ///
  /// Um InkWell em volta do card inteiro roubaria o toque nas fatias: no
  /// celular, tocar numa fatia para ver o valor sairia da tela.
  Widget _cabecalho(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mes = DateFormat.MMMM('pt_BR').format(DateTime.now());

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: widget.onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.pie_chart_outline, color: cs.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Gastos do mês',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  '$mes • somente pagos',
                  style: TextStyle(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (widget.onTap != null)
            Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
        ],
      ),
    );
  }

  Widget _corpo(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (_carregando) {
      return const SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_falhou) {
      return Row(
        children: [
          Expanded(
            child: Text(
              'Não foi possível ler os lançamentos do mês.',
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          ),
          TextButton(onPressed: _recarregar, child: const Text('Tentar')),
        ],
      );
    }

    final dados = _dados!;
    if (dados.semDespesas) {
      return Text(
        'Nenhuma despesa paga neste mês ainda.',
        style: TextStyle(
          color: cs.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      );
    }

    // Em tela estreita o donut e os indicadores empilham: lado a lado, os
    // valores em reais quebram no meio e o card fica ilegivel.
    return LayoutBuilder(
      builder: (context, cotas) {
        final estreito = cotas.maxWidth < 360;

        return Column(
          children: [
            if (estreito) ...[
              Center(child: _donut(dados)),
              const SizedBox(height: 14),
              _indicadores(dados),
            ] else
              Row(
                children: [
                  _donut(dados),
                  const SizedBox(width: 16),
                  Expanded(child: _indicadores(dados)),
                ],
              ),
            const SizedBox(height: 12),
            _legenda(dados),
          ],
        );
      },
    );
  }

  /// De onde veio o gasto do mes: parcela de compra antiga ou lancamento novo.
  ///
  /// As duas linhas somam exatamente o total, por construcao. E a leitura que
  /// o donut nao da: ele diz em que o dinheiro foi, nao quanto do mes ja
  /// estava comprometido antes de o mes comecar.
  Widget _indicadores(ResumoMes dados) {
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _linhaIndicador(
          'Parcelas',
          dados.parcelas,
          Icons.view_timeline_outlined,
        ),
        const SizedBox(height: 8),
        _linhaIndicador(
          'Lançamentos',
          dados.avulsos,
          Icons.receipt_long_outlined,
        ),
        const SizedBox(height: 10),
        Divider(height: 1, color: cs.outlineVariant),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                'Total',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: cs.onSurface,
                ),
              ),
            ),
            Text(
              _moeda.format(dados.despesas),
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _linhaIndicador(String label, double valor, IconData icone) {
    final cs = Theme.of(context).colorScheme;

    return Row(
      children: [
        Icon(icone, size: 15, color: cs.onSurfaceVariant),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
        Text(
          _moeda.format(valor),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ],
    );
  }

  Widget _donut(ResumoMes dados) {
    return SizedBox(
      width: 170,
      height: 170,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: 46,
              startDegreeOffset: -90,
              pieTouchData: PieTouchData(
                touchCallback: (evento, resposta) {
                  final secao = resposta?.touchedSection;
                  // Ao soltar o dedo ou tirar o mouse, volta ao neutro: um
                  // destaque preso numa fatia faria o card mentir no proximo
                  // olhar, mostrando um valor que ninguem pediu.
                  final indice = !evento.isInterestedForInteractions ||
                          secao == null
                      ? -1
                      : secao.touchedSectionIndex;
                  if (indice == _tocado) return;
                  setState(() => _tocado = indice);
                },
              ),
              sections: [
                for (var i = 0; i < dados.fatias.length; i++)
                  PieChartSectionData(
                    value: dados.fatias[i].total,
                    color: dados.fatias[i].cor,
                    // A fatia sob o cursor cresce: sem isso, num donut de seis
                    // cores proximas nao da para saber qual delas o texto do
                    // meio esta descrevendo.
                    radius: i == _tocado ? 36 : 28,
                    showTitle: false,
                  ),
              ],
            ),
          ),
          // IgnorePointer: o texto fica por cima do buraco do donut, e sem
          // isto ele comeria o movimento do mouse que acabou de escolher a
          // fatia.
          IgnorePointer(child: _centro(dados)),
        ],
      ),
    );
  }

  /// O miolo do donut: o total do mes, ou a fatia apontada agora.
  ///
  /// So o numero, sem rotulo: o cabecalho ja diz "Gastos do mes", e repetir a
  /// palavra dentro de um circulo de 92px tirava espaco do que importa.
  Widget _centro(ResumoMes dados) {
    final cs = Theme.of(context).colorScheme;

    final valida = _tocado >= 0 && _tocado < dados.fatias.length;
    if (!valida) {
      return _valor(dados.despesas, 17);
    }

    final fatia = dados.fatias[_tocado];
    return SizedBox(
      width: 86,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            fatia.label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              height: 1.1,
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          _valor(fatia.total, 14),
          Text(
            '${dados.percentual(fatia).toStringAsFixed(1)}%',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fatia.cor,
            ),
          ),
        ],
      ),
    );
  }

  /// O valor em reais encolhido para caber no buraco do donut.
  ///
  /// `FittedBox` e nao um `fontSize` menor fixo: quem gasta mil por mes le o
  /// numero grande, e quem gasta cem mil continua lendo o numero inteiro em
  /// vez de "R$ 100.0...".
  Widget _valor(double valor, double tamanho) {
    return SizedBox(
      width: 86,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          _moeda.format(valor),
          maxLines: 1,
          style: TextStyle(fontSize: tamanho, fontWeight: FontWeight.w900),
        ),
      ),
    );
  }

  /// Legenda de todas as fatias: no celular nao existe passar o mouse, e sem
  /// ela as cores do donut nao dizem nada antes do primeiro toque.
  Widget _legenda(ResumoMes dados) {
    final cs = Theme.of(context).colorScheme;

    return Wrap(
      spacing: 12,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        for (var i = 0; i < dados.fatias.length; i++)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: dados.fatias[i].cor,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '${dados.fatias[i].label} '
                '${dados.percentual(dados.fatias[i]).toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 12,
                  color: i == _tocado ? cs.onSurface : cs.onSurfaceVariant,
                  fontWeight: i == _tocado ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
      ],
    );
  }
}
