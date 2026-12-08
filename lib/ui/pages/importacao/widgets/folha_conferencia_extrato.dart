import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/enum/categoria.dart';
import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/service/importacao/conciliacao_service.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';

/// Mostra o extrato lido diante do que o app ja tem e deixa o usuario escolher
/// o que entra.
///
/// **Nada e gravado sem passar por aqui** -- a mesma regra da importacao de
/// cardapio por foto. Extrato de banco e um palpite sobre a vida do usuario:
/// o arquivo pode ser do mes errado, da conta errada, ou cobrir um periodo que
/// ele ja digitou a mao. Gravar direto transformaria um atalho em um estrago
/// que ninguem desfaz a mao.
///
/// O que importa ver e a **diferenca**: o que e novo fica aberto no alto e
/// marcado, o que parece duplicata fica no meio desmarcado e lado a lado com
/// o lancamento parecido, e o que ja foi importado fica recolhido no fim,
/// porque sobre ele nao ha nada a decidir.
///
/// Devolve os itens aprovados, ou nulo se o usuario desistir.
class FolhaConferenciaExtrato extends StatefulWidget {
  final ResultadoConciliacao conciliacao;

  /// Para onde isso vai ser gravado, para a tela poder dize-lo.
  final String nomeDestino;

  const FolhaConferenciaExtrato({
    super.key,
    required this.conciliacao,
    required this.nomeDestino,
  });

  @override
  State<FolhaConferenciaExtrato> createState() =>
      _FolhaConferenciaExtratoState();
}

class _FolhaConferenciaExtratoState extends State<FolhaConferenciaExtrato> {
  final _moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');
  final _dia = DateFormat('dd/MM');

  /// Os movimentos aprovados, pela posicao na lista.
  ///
  /// A posicao e a chave, e nao o identificador do banco: CSV costuma nao
  /// trazer identificador nenhum, e duas linhas iguais no mesmo dia sao
  /// movimentos diferentes que precisam poder ser marcados em separado.
  late final Set<int> _aprovados;

  /// Categoria escolhida a mao, quando o usuario discordou do palpite.
  final Map<int, Categoria> _categorias = {};

  @override
  void initState() {
    super.initState();
    _aprovados = {
      for (var i = 0; i < widget.conciliacao.movimentos.length; i++)
        if (widget.conciliacao.movimentos[i].marcadoPorPadrao) i,
    };
  }

  /// Os indices de cada grupo, na ordem em que a lista os mostra.
  List<int> _indicesDe(ClassificacaoMovimento c) => [
    for (var i = 0; i < widget.conciliacao.movimentos.length; i++)
      if (widget.conciliacao.movimentos[i].classificacao == c) i,
  ];

  Categoria _categoriaDe(int i) =>
      _categorias[i] ?? widget.conciliacao.movimentos[i].categoriaSugerida;

  List<MovimentoConciliado> get _paraGravar => [
    for (final i in _aprovados.toList()..sort())
      widget.conciliacao.movimentos[i].comCategoria(_categoriaDe(i)),
  ];

  double get _totalAprovado {
    var total = 0.0;
    for (final item in _paraGravar) {
      total += item.movimento.ehSaida
          ? -item.movimento.valor
          : item.movimento.valor;
    }
    return total;
  }

  void _marcar(int i, bool valor) {
    setState(() {
      if (valor) {
        _aprovados.add(i);
      } else {
        _aprovados.remove(i);
      }
    });
  }

  void _todos(List<int> grupo, bool valor) {
    setState(() {
      for (final i in grupo) {
        if (valor) {
          _aprovados.add(i);
        } else {
          _aprovados.remove(i);
        }
      }
    });
  }

  Future<void> _trocarCategoria(int i) async {
    final escolhida = await showModalBottomSheet<Categoria>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            for (final c in Categoria.values)
              ListTile(
                leading: Icon(
                  CategoriaService.icon(c),
                  color: CategoriaService.color(c),
                ),
                title: Text(CategoriaService.toName(c)),
                trailing: _categoriaDe(i) == c
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(ctx, c),
              ),
          ],
        ),
      ),
    );
    if (escolhida != null) setState(() => _categorias[i] = escolhida);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    final novos = _indicesDe(ClassificacaoMovimento.novo);
    final duplicatas = _indicesDe(
      ClassificacaoMovimento.provavelDuplicata,
    );
    final jaImportados = _indicesDe(ClassificacaoMovimento.jaImportado);
    final escolhidos = _paraGravar;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Conferir antes de importar',
                    style: tt.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Para ${widget.nomeDestino}',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: scroll,
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  listExtraScrollEndPadding(),
                ),
                children: [
                  if (novos.isNotEmpty)
                    _grupo(
                      titulo: 'Novos',
                      explicacao:
                          'Não encontrei nada parecido no app. Entram marcados.',
                      indices: novos,
                      cor: cs.primary,
                    ),
                  if (duplicatas.isNotEmpty)
                    _grupo(
                      titulo: 'Já pode estar lançado',
                      explicacao:
                          'Há um lançamento de mesmo valor em data próxima. '
                          'Confira e marque só o que faltar.',
                      indices: duplicatas,
                      cor: cs.tertiary,
                    ),
                  if (jaImportados.isNotEmpty)
                    _jaImportados(jaImportados),
                  if (novos.isEmpty && duplicatas.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        jaImportados.isEmpty
                            ? 'Não encontrei nenhum movimento neste arquivo.'
                            : 'Tudo que está neste arquivo já foi importado '
                                  'antes. Nada a fazer.',
                        style: tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
            ),
            _barraInferior(escolhidos.length),
          ],
        ),
      ),
    );
  }

  Widget _grupo({
    required String titulo,
    required String explicacao,
    required List<int> indices,
    required Color cor,
  }) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final marcados = indices.where(_aprovados.contains).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.circle, size: 10, color: cor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$titulo · ${contar(indices.length, 'movimento', 'movimentos')}',
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: () => _todos(indices, marcados != indices.length),
              child: Text(
                marcados == indices.length ? 'Nenhum' : 'Todos',
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            explicacao,
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        for (final i in indices) _linha(i),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _linha(int i) {
    final item = widget.conciliacao.movimentos[i];
    final mov = item.movimento;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final categoria = _categoriaDe(i);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Checkbox(
                  value: _aprovados.contains(i),
                  onChanged: (v) => _marcar(i, v ?? false),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        mov.descricao,
                        style: tt.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _dia.format(mov.data),
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _moeda.format(mov.valorComSinal),
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            if (item.descricaoParecida != null)
              Padding(
                padding: const EdgeInsets.only(left: 48, top: 2, bottom: 2),
                child: Text(
                  'No app: "${item.descricaoParecida}"'
                  '${item.dataParecida != null ? ' em ${_dia.format(item.dataParecida!)}' : ''}',
                  style: tt.bodySmall?.copyWith(color: cs.tertiary),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(left: 44, top: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  avatar: Icon(
                    CategoriaService.icon(categoria),
                    size: 16,
                    color: CategoriaService.color(categoria),
                  ),
                  label: Text(CategoriaService.toName(categoria)),
                  onPressed: () => _trocarCategoria(i),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// O que ja foi importado fica recolhido: nao da para marcar, e so esta ali
  /// para o usuario entender por que o arquivo tem mais linhas do que a lista.
  Widget _jaImportados(List<int> indices) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        margin: EdgeInsets.zero,
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          leading: Icon(Icons.done_all, color: cs.onSurfaceVariant),
          title: Text(
            'Já importados · ${indices.length}',
            style: tt.titleSmall,
          ),
          subtitle: Text(
            'O banco já identificou estes movimentos antes.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          children: [
            for (final i in indices)
              ListTile(
                dense: true,
                title: Text(
                  widget.conciliacao.movimentos[i].movimento.descricao,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  _dia.format(widget.conciliacao.movimentos[i].movimento.data),
                ),
                trailing: Text(
                  _moeda.format(
                    widget.conciliacao.movimentos[i].movimento.valorComSinal,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _barraInferior(int quantos) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  quantos == 0
                      ? 'Nada selecionado'
                      : contar(quantos, 'movimento', 'movimentos'),
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (quantos > 0)
                  Text(
                    'Saldo: ${_moeda.format(_totalAprovado)}',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: quantos == 0
                ? null
                : () => Navigator.pop(context, _paraGravar),
            child: const Text('Importar'),
          ),
        ],
      ),
    );
  }
}
