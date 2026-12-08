import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';
import 'package:vox_finance/ui/core/service/cardapio/reconhecedor_cardapio.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';

/// Mostra a foto do cardápio com o que o app entendeu marcado em cima dela,
/// e deixa o usuário escolher o que vai ser importado.
///
/// Por que em cima da foto, e não numa lista: conferir uma lista de trinta
/// nomes contra o papel na mão é trabalho que ninguém faz — e a pergunta que
/// importa ("ele pegou tudo? pegou errado onde?") só tem resposta olhando o
/// cardápio. Na imagem, o que ficou de fora salta aos olhos: é o pedaço sem
/// marcação.
class CardapioMarcacaoPage extends StatefulWidget {
  final LeituraCardapio leitura;

  const CardapioMarcacaoPage({super.key, required this.leitura});

  @override
  State<CardapioMarcacaoPage> createState() => _CardapioMarcacaoPageState();
}

class _CardapioMarcacaoPageState extends State<CardapioMarcacaoPage> {
  final _moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');

  /// Quais itens entram, por índice na leitura.
  late final Set<int> _marcados;

  @override
  void initState() {
    super.initState();
    // Tudo marcado de saída: o normal é querer o cardápio inteiro, e desmarcar
    // dois enganos é menos trabalho que marcar trinta acertos.
    _marcados = {for (var i = 0; i < widget.leitura.itens.length; i++) i};
  }

  void _alternar(int indice) {
    setState(() {
      if (!_marcados.remove(indice)) _marcados.add(indice);
    });
  }

  void _todos(bool marcar) {
    setState(() {
      _marcados.clear();
      if (marcar) {
        _marcados.addAll(
          [for (var i = 0; i < widget.leitura.itens.length; i++) i],
        );
      }
    });
  }

  void _continuar() {
    final escolhidos = <ItemCardapio>[
      for (var i = 0; i < widget.leitura.itens.length; i++)
        if (_marcados.contains(i)) widget.leitura.itens[i].item,
    ];
    Navigator.pop(context, escolhidos);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final total = widget.leitura.itens.length;
    final marcados = _marcados.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Confira na foto'),
        actions: [
          IconButton(
            tooltip: 'Ver o texto lido pelo OCR',
            onPressed: _verTextoLido,
            icon: const Icon(Icons.text_snippet_outlined),
          ),
          IconButton(
            tooltip: marcados == total ? 'Desmarcar todos' : 'Marcar todos',
            onPressed: () => _todos(marcados != total),
            icon: Icon(
              marcados == total
                  ? Icons.check_box_outlined
                  : Icons.check_box_outline_blank,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (total == 0) _nadaLido(cs) else _aviso(cs),
          Expanded(child: _foto(cs)),
        ],
      ),
      bottomNavigationBar: _barra(cs, marcados),
    );
  }

  /// Mostra o texto cru que o OCR enxergou.
  ///
  /// Fica aqui, e nao so na tela anterior, porque e aqui que o usuario
  /// descobre que faltou item: a pergunta seguinte e sempre "o OCR leu essa
  /// linha e eu errei o pareamento, ou ele nem leu?".
  void _verTextoLido() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final tt = Theme.of(ctx).textTheme;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          builder: (_, scroll) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Texto lido pelo OCR', style: tt.titleMedium),
                const SizedBox(height: 12),
                Expanded(
                  child: SingleChildScrollView(
                    controller: scroll,
                    child: SelectableText(
                      widget.leitura.textoBruto.trim().isEmpty
                          ? 'O OCR nao enxergou texto nenhum nesta foto. '
                              'Tente mais luz, menos angulo, e enquadrando '
                              'so uma parte do cardapio de cada vez.'
                          : widget.leitura.textoBruto,
                      style: tt.bodySmall,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Quando o OCR não achou item nenhum.
  ///
  /// A foto continua na tela de propósito: olhar o cardápio inteiro sem uma
  /// marcação sequer já diz se a foto saiu tremida, cortada ou escura — o
  /// que uma mensagem de erro sozinha nunca diria.
  Widget _nadaLido(ColorScheme cs) {
    final tt = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      color: cs.errorContainer,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Nenhum item com preço foi reconhecido nesta foto.',
            style: tt.bodyMedium?.copyWith(color: cs.onErrorContainer),
          ),
          const SizedBox(height: 2),
          Text(
            'Veja o texto lido no botão acima. Enquadrar uma seção de cada '
            'vez costuma resolver.',
            style: tt.bodySmall?.copyWith(color: cs.onErrorContainer),
          ),
          const SizedBox(height: 2),
          Text(
            _resumoDaImagem(),
            style: tt.labelSmall?.copyWith(color: cs.onErrorContainer),
          ),
        ],
      ),
    );
  }

  Widget _aviso(ColorScheme cs) {
    final tt = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      color: cs.surfaceContainerHigh,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Toque numa marcação para tirá-la ou devolvê-la. Zoom com dois '
            'dedos.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          // Diagnóstico curto, e não só enfeite: quando a foto não aparece,
          // é esta linha que diz se o problema foi medir a imagem, achar o
          // arquivo ou desenhar. Sem ela, tela preta não explica nada.
          Text(
            _resumoDaImagem(),
            style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  String _resumoDaImagem() {
    final l = widget.leitura.larguraImagem.round();
    final a = widget.leitura.alturaImagem.round();
    final bytes = widget.leitura.bytesImagem;
    final kb =
        bytes == null ? 'sem bytes' : '${(bytes.length / 1024).round()} KB';

    return '$l x $a px · $kb · ${widget.leitura.itens.length} itens';
  }

  /// Um recado no lugar da foto, quando não dá para mostrá-la.
  Widget _recado(String texto, ColorScheme cs) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          texto,
          textAlign: TextAlign.center,
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: cs.onSurfaceVariant),
        ),
      ),
    );
  }

  Widget _foto(ColorScheme cs) {
    final largura = widget.leitura.larguraImagem;
    final altura = widget.leitura.alturaImagem;
    final bytes = widget.leitura.bytesImagem;

    if (bytes == null || largura <= 0 || altura <= 0) {
      return _recado(
        'Não consegui carregar a foto para mostrar aqui, então não dá para '
        'desenhar as marcações. Os itens lidos continuam valendo: toque em '
        'Continuar.',
        cs,
      );
    }

    // A moldura é proposital: se ela aparecer e a foto não, o problema é a
    // imagem; se nem a moldura aparecer, é o layout. Um pixel que responde
    // essa pergunta sozinho vale mais que um palpite.
    return InteractiveViewer(
      maxScale: 8,
      child: Center(
        child: AspectRatio(
          aspectRatio: largura / altura,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: cs.outlineVariant),
              color: cs.surfaceContainerHighest,
            ),
            child: LayoutBuilder(
              builder: (context, limites) {
                // O AspectRatio já garantiu a proporção, então uma escala só
                // serve para os dois eixos — e é ela que mantém cada
                // marcação exatamente em cima do item.
                final escala = limites.maxWidth / largura;

                return Stack(
                  children: [
                    Positioned.fill(
                      child: Image.memory(
                        bytes,
                        fit: BoxFit.fill,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, erro, __) => _recado(
                          'Não foi possível decodificar a imagem. $erro',
                          cs,
                        ),
                      ),
                    ),
                    for (var i = 0; i < widget.leitura.itens.length; i++)
                      _marcacao(i, escala, cs),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _marcacao(int indice, double escala, ColorScheme cs) {
    final posicionado = widget.leitura.itens[indice];
    final marcado = _marcados.contains(indice);

    // Uma folga em volta: a caixa do OCR encosta nas letras, e o retângulo
    // colado no texto esconde justamente o que o usuário quer conferir.
    const folga = 2.0;

    final esquerda = posicionado.esquerda * escala - folga;
    final topo = posicionado.topo * escala - folga;
    final largura = (posicionado.direita - posicionado.esquerda) * escala +
        folga * 2;
    final altura = (posicionado.base - posicionado.topo) * escala + folga * 2;

    final cor = marcado ? cs.primary : cs.outline;

    return Positioned(
      left: esquerda,
      top: topo,
      width: largura,
      height: altura,
      child: GestureDetector(
        onTap: () => _alternar(indice),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: cor,
              width: marcado ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(4),
            color: marcado
                ? cs.primary.withValues(alpha: 0.18)
                : cs.surface.withValues(alpha: 0.45),
          ),
          alignment: Alignment.centerRight,
          child: marcado
              ? null
              // Riscado só no que saiu: diz "este eu não vou importar" sem
              // tapar o texto do cardápio.
              : Icon(Icons.block, size: altura * 0.6, color: cs.outline),
        ),
      ),
    );
  }

  Widget _barra(ColorScheme cs, int marcados) {
    final tt = Theme.of(context).textTheme;
    final total = widget.leitura.itens.length;

    return SafeArea(
      child: Material(
        color: cs.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$marcados de ${contar(total, 'item marcado', 'itens marcados')}',
                      style: tt.titleSmall,
                    ),
                    Text(
                      marcados == 0
                          ? 'Nada vai ser importado'
                          : 'Soma dos preços: ${_moeda.format(_somaMarcados())}',
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: marcados == 0 ? null : _continuar,
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Continuar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Soma dos preços marcados.
  ///
  /// Não é o valor de uma conta — é conferência: um total absurdo denuncia
  /// na hora um preço que o OCR leu com uma casa a mais.
  double _somaMarcados() {
    var soma = 0.0;
    for (final indice in _marcados) {
      soma += widget.leitura.itens[indice].item.preco;
    }
    return soma;
  }
}
