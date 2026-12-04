import 'package:flutter/material.dart';

/// O "pegador" de uma folha que **não** pode usar o nativo.
///
/// A regra, descoberta na marra:
///
/// - **Folha comum** → `showDragHandle: true` no `showModalBottomSheet`. O
///   pegador nativo sai do tema, tem as medidas da spec e é anunciado para
///   leitor de tela. Use sempre que der.
/// - **Folha com [DraggableScrollableSheet]** → este widget, dentro do
///   conteúdo. O pegador nativo pertence à **rota**, e numa folha arrastável o
///   cartão se move por dentro dela: o nativo fica parado no topo da caixa
///   enquanto o cartão sobe e desce, então a distância entre os dois muda
///   conforme o usuário arrasta. Não é um desalinhamento fixo que se conserta
///   com cor e raio — some só tirando o nativo.
///
/// Medidas e cor da spec do M3, iguais às do nativo, para as folhas dos dois
/// tipos ficarem indistinguíveis.
class PegadorFolha extends StatelessWidget {
  const PegadorFolha({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Alça para arrastar',
      child: Center(
        child: Container(
          width: 32,
          height: 4,
          margin: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .onSurfaceVariant
                .withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}
