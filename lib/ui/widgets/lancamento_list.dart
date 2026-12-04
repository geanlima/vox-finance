// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

import 'package:vox_finance/ui/core/enum/forma_pagamento.dart';
import 'package:vox_finance/ui/data/models/lancamento.dart';
import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/theme/app_theme.dart';
import 'package:vox_finance/ui/widgets/money_text.dart';

class LancamentoList extends StatelessWidget {
  final List<Lancamento> lancamentos;
  final NumberFormat currency;
  final DateFormat dateHoraFormat;
  final void Function(Lancamento) onEditar;
  final void Function(Lancamento) onExcluir;
  final void Function(Lancamento)? onPagar;
  final void Function(Lancamento)? onVerItensFatura;

  const LancamentoList({
    super.key,
    required this.lancamentos,
    required this.currency,
    required this.dateHoraFormat,
    required this.onEditar,
    required this.onExcluir,
    this.onPagar,
    this.onVerItensFatura,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (lancamentos.isEmpty) {
      return const Center(child: Text('Nenhum lançamento nesse dia.'));
    }

    final theme = Theme.of(context);
    final tt = theme.textTheme;
    final vox = VoxCores.of(context);
    final primary = theme.colorScheme.primary;
    final secondary = theme.colorScheme.secondary;
    // Cores dos botões de ação do slidable (confirmar / excluir): aqui verde e
    // vermelho são convenção de botão, não semântica de valor.
    final success = vox.receita;
    final danger = colors.error;

    return ListView.separated(
      padding: EdgeInsets.only(bottom: listScrollBottomInset(context)),
      itemCount: lancamentos.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final lanc = lancamentos[index];
        final isFatura = lanc.pagamentoFatura;

        final statusTexto = lanc.pago ? 'Pago' : 'Pendente';
        // O status é texto de apoio, não alarme: "pendente dentro do prazo"
        // não é vermelho nem laranja. Antes esta cor pintava até o título do
        // lançamento de `Colors.orange` puro.
        final statusCor = colors.onSurfaceVariant;

        final bool ehParcelado = lanc.exibirRotuloParcelaNaLista;

        // 🔹 tipo (entrada x saída)
        final bool ehReceita = lanc.tipoMovimento == TipoMovimento.receita;

        // Só receita tem cor. Despesa e pagamento de fatura são neutros: o
        // vermelho do app ficou reservado para atraso, e uma fatura dentro do
        // prazo não é atraso nenhum.
        final sentidoValor =
            ehReceita ? SentidoValor.receita : SentidoValor.neutro;

        return Slidable(
          key: ValueKey(lanc.id ?? '${lanc.descricao}-$index'),

          // 👉 esquerda: pagar / ver itens fatura
          startActionPane: ActionPane(
            motion: const DrawerMotion(),
            extentRatio: isFatura ? 0.35 : 0.20,
            children: [
              if (!lanc.pago && onPagar != null)
                CustomSlidableAction(
                  onPressed: (_) => onPagar!(lanc),
                  backgroundColor: success,
                  borderRadius: BorderRadius.circular(12),
                  child: const Icon(
                    Icons.check_circle,
                    size: 28,
                    color: Colors.white,
                  ),
                ),
              if (isFatura && onVerItensFatura != null)
                CustomSlidableAction(
                  onPressed: (_) => onVerItensFatura!(lanc),
                  backgroundColor: secondary,
                  borderRadius: BorderRadius.circular(12),
                  child: const Icon(
                    Icons.receipt_long,
                    size: 28,
                    color: Colors.white,
                  ),
                ),
            ],
          ),

          // 👉 direita: editar / excluir
          endActionPane: ActionPane(
            motion: const DrawerMotion(),
            extentRatio: 0.35,
            children: [
              CustomSlidableAction(
                onPressed: (_) => onEditar(lanc),
                backgroundColor: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                child: Icon(Icons.edit, size: 28, color: primary),
              ),
              CustomSlidableAction(
                onPressed: (_) => onExcluir(lanc),
                backgroundColor: danger,
                borderRadius: BorderRadius.circular(12),
                child: const Icon(Icons.delete, size: 28, color: Colors.white),
              ),
            ],
          ),

          child: Card(
            // Sem estilo local: borda, raio e elevação vêm do `cardTheme`.
            // Era aqui que os lançamentos ganhavam sombra e raio 12 enquanto a
            // Home usava card chapado com borda e raio 16 — as duas telas que
            // mais se alternam, sem se parecer.
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap:
                  isFatura && onVerItensFatura != null
                      ? () => onVerItensFatura!(lanc)
                      : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                child:
                    isFatura
                        // =========================
                        //  L A Y O U T   F A T U R A
                        // =========================
                        ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              radius: 22,
                              child: Icon(lanc.formaPagamento.icon, size: 24),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  MoneyText(
                                    lanc.valor,
                                    sentido: sentidoValor,
                                    style: tt.titleLarge,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${lanc.descricao} (Pagamento de fatura)',
                                    style: tt.bodyMedium,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Status: $statusTexto',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: statusCor,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    dateHoraFormat.format(lanc.dataHora),
                                    // Preto fixo some no tema escuro: era
                                    // esta data que ficava ilegivel.
                                    style: tt.bodySmall
                                        ?.copyWith(color: colors.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                        // ==============================
                        //  L A Y O U T   N O R M A L
                        // ==============================
                        : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              radius: 22,
                              child: Icon(lanc.formaPagamento.icon, size: 24),
                            ),
                            const SizedBox(width: 12),

                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (lanc.descricao.isNotEmpty) ...[
                                    // A descrição é o nome da coisa, não um
                                    // status: cor neutra. Era `orange.shade700`
                                    // e deixava a linha inteira laranja.
                                    Text(
                                      lanc.descricao,
                                      style: tt.bodyMedium,
                                    ),
                                    const SizedBox(height: 4),
                                  ],

                                  // 🔹 badge "Receita" / "Despesa"
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      // Despesa deixa de ser vermelha aqui
                                      // também: o chip diz o tipo, e tipo não
                                      // é gravidade.
                                      color: ehReceita
                                          ? vox.receitaContainer
                                          : colors.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      ehReceita ? 'Receita' : 'Despesa',
                                      style: tt.labelMedium?.copyWith(
                                        color: ehReceita
                                            ? vox.onReceitaContainer
                                            : colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),

                                  Text(
                                    'Status: $statusTexto',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: statusCor,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (ehParcelado) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'Parcela ${lanc.parcelaNumero}/${lanc.parcelaTotal}',
                                      style: tt.bodySmall
                                          ?.copyWith(color: colors.onSurfaceVariant),
                                    ),
                                  ],
                                  const SizedBox(height: 2),
                                  Text(
                                    dateHoraFormat.format(lanc.dataHora),
                                    // Preto fixo some no tema escuro: era
                                    // esta data que ficava ilegivel.
                                    style: tt.bodySmall
                                        ?.copyWith(color: colors.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(width: 8),

                            // 🔹 valor (verde se receita, normal se despesa)
                            MoneyText(
                              lanc.valor,
                              sentido: sentidoValor,
                              textAlign: TextAlign.right,
                            ),
                          ],
                        ),
              ),
            ),
          ),
        );
      },
    );
  }
}
