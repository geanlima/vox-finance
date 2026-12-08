import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/service/previsao_fluxo_caixa_service.dart';
import 'package:vox_finance/ui/data/service/db_service.dart';
import 'package:vox_finance/ui/widgets/app_drawer.dart';

/// Mostra quanto entra, quanto sai e quanto sobra em cada um dos proximos
/// meses.
///
/// O resto do aplicativo responde para onde o dinheiro foi. Esta tela existe
/// para a pergunta que faltava: para onde ele vai. Nenhum dado novo e pedido
/// ao usuario -- tudo sai do que ele ja cadastrou.
class PrevisaoFluxoCaixaPage extends StatefulWidget {
  static const String routeName = '/previsao-fluxo-caixa';

  const PrevisaoFluxoCaixaPage({super.key});

  @override
  State<PrevisaoFluxoCaixaPage> createState() => _PrevisaoFluxoCaixaPageState();
}

class _PrevisaoFluxoCaixaPageState extends State<PrevisaoFluxoCaixaPage> {
  final _moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');
  final _mesAno = DateFormat('MMMM yyyy', 'pt_BR');

  int _horizonte = 6;
  bool _carregando = true;
  PrevisaoFluxoCaixa? _previsao;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });

    try {
      final db = await DbService.instance.db;
      final previsao = await projetarFluxoCaixa(
        db,
        referencia: DateTime.now(),
        meses: _horizonte,
      );
      if (!mounted) return;
      setState(() => _previsao = previsao);
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = '$e');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  void _trocarHorizonte(int meses) {
    if (meses == _horizonte) return;
    setState(() => _horizonte = meses);
    _carregar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Previsão de fluxo'),
        actions: [
          IconButton(
            tooltip: 'Recalcular',
            onPressed: _carregando ? null : _carregar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      drawer: const AppDrawer(currentRoute: PrevisaoFluxoCaixaPage.routeName),
      body: _corpo(context),
    );
  }

  Widget _corpo(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (_erro != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Não consegui montar a previsão: $_erro',
            style: TextStyle(color: cs.error),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final previsao = _previsao;
    if (previsao == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      padding: listViewPaddingWithBottomInset(
        context,
        const EdgeInsets.fromLTRB(16, 16, 16, 16),
      ),
      children: [
        _seletorHorizonte(),
        const SizedBox(height: 12),
        _cartaoResumo(previsao, theme),
        const SizedBox(height: 12),
        for (final mes in previsao.meses) ...[
          _cartaoMes(mes, theme),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 8),
        Text(
          'A previsão usa contas em aberto, faturas não pagas, despesas fixas '
          'e fontes de renda fixas já cadastradas. Os meses que o aplicativo '
          'ainda não gerou entram pelo valor do cadastro.',
          style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _seletorHorizonte() {
    return SegmentedButton<int>(
      segments: const [
        ButtonSegment(value: 6, label: Text('6 meses')),
        ButtonSegment(value: 12, label: Text('12 meses')),
      ],
      selected: {_horizonte},
      onSelectionChanged: _carregando ? null : (s) => _trocarHorizonte(s.first),
    );
  }

  Widget _cartaoResumo(PrevisaoFluxoCaixa previsao, ThemeData theme) {
    final cs = theme.colorScheme;
    final alerta = previsao.primeiroMesNegativo;
    final sobra = previsao.saldoFinal;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Próximos $_horizonte meses',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _linha(
              'Previsto a entrar',
              previsao.totalEntradas,
              theme,
              cor: cs.primary,
            ),
            _linha(
              'Previsto a sair',
              previsao.totalSaidas,
              theme,
              cor: cs.error,
            ),
            const Divider(height: 20),
            _linha(
              sobra < 0 ? 'Falta no período' : 'Sobra no período',
              sobra,
              theme,
              cor: sobra < 0 ? cs.error : cs.primary,
              destaque: true,
            ),
            if (previsao.vencidoEmAberto > 0) ...[
              const SizedBox(height: 12),
              Text(
                'Fora da conta acima: '
                '${_moeda.format(previsao.vencidoEmAberto)} já venceu e '
                'continua em aberto.',
                style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
              ),
            ],
            if (alerta != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: cs.onErrorContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${_tituloMes(alerta.mes)} fecha no vermelho em '
                        '${_moeda.format(alerta.saldo.abs())}.',
                        style: TextStyle(color: cs.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cartaoMes(MesPrevisto mes, ThemeData theme) {
    final cs = theme.colorScheme;

    // O mes negativo e o motivo da tela existir: ele muda de cor inteiro, e
    // nao so o numero do saldo, para nao passar batido numa rolagem rapida.
    final corTexto = mes.negativo ? cs.onErrorContainer : null;

    return Card(
      color: mes.negativo ? cs.errorContainer : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _tituloMes(mes.mes),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: corTexto,
                    ),
                  ),
                ),
                if (mes.negativo)
                  Icon(Icons.trending_down, color: cs.onErrorContainer),
              ],
            ),
            const SizedBox(height: 10),
            _linha('Entra', mes.entradas, theme, cor: corTexto ?? cs.primary),
            _linha('Sai', mes.saidas, theme, cor: corTexto ?? cs.error),
            _linha(
              'Saldo do mês',
              mes.saldo,
              theme,
              cor: corTexto ?? (mes.saldo < 0 ? cs.error : cs.onSurface),
              destaque: true,
            ),
            _linha(
              'Acumulado',
              mes.acumulado,
              theme,
              cor:
                  corTexto ??
                  (mes.acumulado < 0 ? cs.error : cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _linha(
    String rotulo,
    double valor,
    ThemeData theme, {
    Color? cor,
    bool destaque = false,
  }) {
    final estilo =
        (destaque ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium)
            ?.copyWith(color: cor);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(rotulo, style: estilo)),
          Text(_moeda.format(valor), style: estilo),
        ],
      ),
    );
  }

  String _tituloMes(DateTime mes) {
    final nome = _mesAno.format(mes);
    return nome[0].toUpperCase() + nome.substring(1);
  }
}
