import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';
import 'package:vox_finance/ui/data/models/consumo_item.dart';
import 'package:vox_finance/ui/data/models/lancamento.dart';
import 'package:vox_finance/ui/data/modules/lancamentos/lancamento_repository.dart';
import 'package:vox_finance/ui/data/modules/produtos/consumo_item_repository.dart';

/// As contas lançadas a partir do catálogo, abertas item por item.
///
/// É o que justifica guardar `consumo_itens`: sem esta tela o detalhe da
/// conta seria dado escrito e nunca lido, e aí bastaria o valor total no
/// lançamento.
class ContasConsumidasPage extends StatefulWidget {
  const ContasConsumidasPage({super.key});

  static const routeName = '/contas-consumidas';

  @override
  State<ContasConsumidasPage> createState() => _ContasConsumidasPageState();
}

class _ContasConsumidasPageState extends State<ContasConsumidasPage> {
  final _itensRepo = ConsumoItemRepository();
  final _lancamentoRepo = LancamentoRepository();

  final _moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');
  final _data = DateFormat('dd/MM/yyyy');

  List<_Conta> _contas = const [];
  bool _carregando = true;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);

    await _itensRepo.limparOrfaos();

    final ids = await _itensRepo.lancamentosComItens();
    final lancamentos = await _lancamentoRepo.getByIds(ids.toSet());

    final contas = <_Conta>[];
    for (final id in ids) {
      final lancamento = lancamentos[id];
      if (lancamento == null) continue;
      contas.add(_Conta(
        lancamento: lancamento,
        itens: await _itensRepo.doLancamento(id),
      ));
    }

    if (!mounted) return;
    setState(() {
      _contas = contas;
      _carregando = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Contas lançadas')),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _contas.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Nenhuma conta foi lançada a partir do catálogo ainda.',
                      style: tt.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: listViewPaddingWithBottomInset(
                    context,
                    const EdgeInsets.symmetric(vertical: 8),
                  ),
                  itemCount: _contas.length,
                  itemBuilder: (_, i) => _cartaoDaConta(_contas[i], cs, tt),
                ),
    );
  }

  Widget _cartaoDaConta(_Conta conta, ColorScheme cs, TextTheme tt) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(conta.lancamento.descricao),
        subtitle: Text(
          '${_data.format(conta.lancamento.dataHora)} • '
          '${contar(conta.itens.length, 'item', 'itens')}',
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        trailing: Text(
          _moeda.format(conta.lancamento.valor),
          style: tt.titleSmall,
        ),
        children: [
          for (final item in conta.itens)
            ListTile(
              dense: true,
              title: Text(item.nome),
              subtitle: Text(
                '${_quantidadeLegivel(item.quantidade)} × '
                '${_moeda.format(item.precoUnitario)}',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              trailing: Text(_moeda.format(item.total)),
            ),
          if (_diferencaDoTotal(conta).abs() >= 0.01)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                // O usuário pode mexer no valor no formulário (gorjeta, taxa,
                // desconto). Dizer isso é melhor que mostrar duas somas
                // diferentes e deixar ele achar que a tela errou.
                'O valor lançado difere da soma dos itens em '
                '${_moeda.format(_diferencaDoTotal(conta).abs())}.',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }

  double _diferencaDoTotal(_Conta conta) =>
      conta.lancamento.valor - conta.somaDosItens;

  /// `2` e não `2.0`; `0,5` quando houver fração.
  String _quantidadeLegivel(double quantidade) {
    if (quantidade == quantidade.roundToDouble()) {
      return quantidade.round().toString();
    }
    return NumberFormat('0.##', 'pt_BR').format(quantidade);
  }
}

class _Conta {
  final Lancamento lancamento;
  final List<ConsumoItem> itens;

  const _Conta({required this.lancamento, required this.itens});

  double get somaDosItens =>
      itens.fold(0.0, (soma, item) => soma + item.total);
}
