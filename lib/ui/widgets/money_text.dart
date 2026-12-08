import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/theme/app_theme.dart';

/// O que um valor **significa** na tela. A cor sai daqui, nunca do gosto de
/// quem escreveu a tela.
///
/// Antes disto, verde, vermelho e laranja eram escolhidos por uma regra
/// diferente em cada lugar, e o resultado contradizia o usuário:
///
/// - `R$ 0,00` em vermelho com "Pendente", em 3 das 5 linhas da Home. Zero não
///   é alarme — é a melhor notícia possível.
/// - `Total geral R$ 32.082,87` e `Faturas cartão R$ 55.168,23` em **verde**,
///   em Contas a pagar. São dívidas.
/// - "Pendente" em laranja numa linha e em vermelho-carmim na seguinte, na
///   mesma lista.
/// - `statusCor = lanc.pago ? Colors.green : Colors.orange` pintando o
///   **título** do lançamento de laranja.
///
/// A regra agora é uma só, e cabe numa linha por caso.
enum SentidoValor {
  /// O padrão. Um valor é só um número: nem bom, nem ruim.
  ///
  /// Despesa prevista, total a pagar, limite, saldo de fatura em dia — tudo
  /// isso é neutro. Dívida **nunca** é verde e zero **nunca** é vermelho.
  neutro,

  /// Dinheiro entrando. Só receita.
  receita,

  /// Está atrasado. Só isso: vencido, em atraso.
  ///
  /// Não serve para "pendente dentro do prazo", que é [neutro].
  atrasado,

  /// Perto de estourar um limite — uma métrica passando do primeiro alerta.
  atencao,
}

/// Um valor em reais, com a cor certa para o que ele significa e os dígitos
/// alinhados.
///
/// ```dart
/// MoneyText(conta.valor)                                  // neutro
/// MoneyText(lanc.valor, sentido: SentidoValor.receita)
/// MoneyText(c.valor, sentido: c.vencida ? SentidoValor.atrasado
///                                       : SentidoValor.neutro)
/// ```
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.valor, {
    super.key,
    this.sentido = SentidoValor.neutro,
    this.style,
    this.textAlign,
    this.maxLines = 1,
  });

  final double valor;
  final SentidoValor sentido;

  /// Por padrão `titleMedium` — o tamanho de valor dentro de lista. Passe
  /// outro para um valor hero ou para uma linha de apoio; a **cor** do style
  /// é ignorada, porque quem manda nela é [sentido].
  final TextStyle? style;

  final TextAlign? textAlign;
  final int maxLines;

  static final NumberFormat _fmt = NumberFormat.simpleCurrency(locale: 'pt_BR');

  /// A cor de um [SentidoValor] no tema atual, para quem precisa pintar algo
  /// que não é um [MoneyText] — um ícone, um chip de status — e tem de
  /// combinar com o valor ao lado.
  static Color cor(BuildContext context, SentidoValor sentido) {
    final cs = Theme.of(context).colorScheme;
    final vox = VoxCores.of(context);
    switch (sentido) {
      case SentidoValor.neutro:
        return cs.onSurface;
      case SentidoValor.receita:
        return vox.receita;
      case SentidoValor.atrasado:
        return cs.error;
      case SentidoValor.atencao:
        return vox.atencao;
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.titleMedium;
    return Text(
      _fmt.format(valor),
      maxLines: maxLines,
      textAlign: textAlign,
      overflow: TextOverflow.ellipsis,
      style: base?.copyWith(color: cor(context, sentido)),
    );
  }
}
