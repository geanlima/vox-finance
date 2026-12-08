import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';
import 'package:vox_finance/ui/core/service/cardapio/comparacao_cardapio.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';

/// Mostra o cardápio lido diante do catálogo e deixa o usuário escolher o que
/// entra.
///
/// Por que escolha item a item, e não um "salvar tudo": quem já corrigiu o
/// preço de um produto à mão não quer que a próxima foto o desfaça. O que
/// importa ver aqui é a **diferença** — por isso novos e preços trocados
/// ficam abertos no alto, e o que não mudou fica recolhido no fim.
///
/// Devolve os itens aprovados, ou nulo se o usuário desistir.
class FolhaDiferencasCardapio extends StatefulWidget {
  final ComparacaoCardapio comparacao;

  /// Nome do local, para a tela dizer onde isso vai ser gravado.
  final String? nomeLocal;

  const FolhaDiferencasCardapio({
    super.key,
    required this.comparacao,
    this.nomeLocal,
  });

  @override
  State<FolhaDiferencasCardapio> createState() =>
      _FolhaDiferencasCardapioState();
}

class _FolhaDiferencasCardapioState extends State<FolhaDiferencasCardapio> {
  final _moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');

  /// Os itens aprovados, por nome em minúsculas.
  late final Set<String> _aprovados;

  @override
  void initState() {
    super.initState();
    // Tudo aprovado de saída: o caso comum é querer a atualização inteira, e
    // desmarcar uma exceção é menos trabalho que marcar trinta acertos.
    _aprovados = {
      for (final item in widget.comparacao.novos) item.nome.toLowerCase(),
      for (final item in widget.comparacao.precosMudados)
        item.nome.toLowerCase(),
    };
  }

  List<ItemCardapio> get _paraGravar => [
    for (final item in [
      ...widget.comparacao.novos,
      ...widget.comparacao.precosMudados,
    ])
      if (_aprovados.contains(item.nome.toLowerCase())) item.paraGravar,
  ];

  void _marcar(ItemComparado item, bool valor) {
    setState(() {
      if (valor) {
        _aprovados.add(item.nome.toLowerCase());
      } else {
        _aprovados.remove(item.nome.toLowerCase());
      }
    });
  }

  void _todos(List<ItemComparado> grupo, bool valor) {
    setState(() {
      for (final item in grupo) {
        if (valor) {
          _aprovados.add(item.nome.toLowerCase());
        } else {
          _aprovados.remove(item.nome.toLowerCase());
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.comparacao;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final escolhidos = _paraGravar;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      builder: (_, scroll) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              c.semMudancas ? 'Nada mudou no cardápio' : 'O que vai mudar',
              style: tt.titleMedium,
            ),
            const SizedBox(height: 2),
            Text(
              widget.nomeLocal == null
                  ? 'Sem local — estes produtos ficam soltos no catálogo.'
                  : 'No local ${widget.nomeLocal}.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                controller: scroll,
                children: [
                  if (c.semMudancas) _nadaMudou(cs, tt),
                  if (c.novos.isNotEmpty)
                    _grupoEscolhivel(
                      titulo: 'Produtos novos',
                      itens: c.novos,
                      cs: cs,
                      tt: tt,
                    ),
                  if (c.precosMudados.isNotEmpty)
                    _grupoEscolhivel(
                      titulo: 'Mudaram de preço',
                      itens: c.precosMudados,
                      cs: cs,
                      tt: tt,
                    ),
                  if (c.iguais.isNotEmpty)
                    _grupoRecolhido(
                      titulo: 'Já no catálogo, sem mudança',
                      itens: c.iguais,
                      recado: null,
                      cs: cs,
                      tt: tt,
                    ),
                  if (c.naoVeioNaFoto.isNotEmpty)
                    _grupoRecolhido(
                      titulo: 'No catálogo, não vieram nesta foto',
                      itens: c.naoVeioNaFoto,
                      recado:
                          'Ninguém é apagado: pode ser item que saiu do '
                          'cardápio, mas também pode ser trecho que o OCR '
                          'não leu ou outra página por fotografar.',
                      cs: cs,
                      tt: tt,
                    ),
                ],
              ),
            ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      c.semMudancas ? 'Fechar' : 'Voltar e corrigir',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: escolhidos.isEmpty
                        ? null
                        : () => Navigator.pop(context, escolhidos),
                    child: Text(
                      escolhidos.isEmpty
                          ? 'Nada marcado'
                          : 'Atualizar ${escolhidos.length}',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _nadaMudou(ColorScheme cs, TextTheme tt) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline, color: cs.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'O que esta foto trouxe já está no catálogo, com os mesmos '
              'preços. Não há nada para atualizar.',
              style: tt.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }

  Widget _grupoEscolhivel({
    required String titulo,
    required List<ItemComparado> itens,
    required ColorScheme cs,
    required TextTheme tt,
  }) {
    final marcados = itens
        .where((i) => _aprovados.contains(i.nome.toLowerCase()))
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${titulo.toUpperCase()} · $marcados/${itens.length}',
                  style: tt.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    letterSpacing: 1,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => _todos(itens, marcados < itens.length),
                child: Text(
                  marcados < itens.length ? 'Marcar todos' : 'Desmarcar',
                ),
              ),
            ],
          ),
        ),
        for (final item in itens) _linhaEscolhivel(item, cs, tt),
      ],
    );
  }

  Widget _linhaEscolhivel(ItemComparado item, ColorScheme cs, TextTheme tt) {
    final marcado = _aprovados.contains(item.nome.toLowerCase());
    final anterior = item.precoAnterior;

    return CheckboxListTile(
      value: marcado,
      onChanged: (v) => _marcar(item, v ?? false),
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(item.nome),
      subtitle: anterior == null
          ? Text('Produto novo', style: tt.bodySmall)
          : Text(
              '${_moeda.format(anterior)} → ${_moeda.format(item.preco)}',
              style: tt.bodySmall?.copyWith(
                color: item.preco > anterior ? cs.error : cs.primary,
              ),
            ),
      secondary: Text(_moeda.format(item.preco), style: tt.titleSmall),
    );
  }

  Widget _grupoRecolhido({
    required String titulo,
    required List<ItemComparado> itens,
    required String? recado,
    required ColorScheme cs,
    required TextTheme tt,
  }) {
    return Theme(
      // Sem a linha divisória do ExpansionTile: dentro de uma folha que já
      // tem divisor embaixo, duas linhas seguidas viram sujeira visual.
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text(
          '$titulo · ${contar(itens.length, 'item', 'itens')}',
          style: tt.labelSmall?.copyWith(
            color: cs.onSurfaceVariant,
            letterSpacing: 1,
          ),
        ),
        children: [
          if (recado != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                recado,
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          for (final item in itens)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(item.nome),
              trailing: Text(_moeda.format(item.preco), style: tt.bodySmall),
            ),
        ],
      ),
    );
  }
}
