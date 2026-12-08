import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Os blocos que a Home pode mostrar, na ordem em que aparecem.
///
/// `chave` e o que vai para o disco. E uma string fixa de proposito: se a
/// preferencia fosse gravada pelo indice do enum, bastaria alguem inserir um
/// bloco no meio desta lista para que a escolha do usuario passasse a apontar
/// para outro bloco, em silencio. A chave nunca deve ser renomeada; o nome do
/// enum e o titulo, sim.
enum BlocoHome {
  entrouSaiuSobrou(
    chave: 'entrou_saiu_sobrou',
    titulo: 'Entrou, saiu e sobrou',
    descricao:
        'O mês em três números, mais quanto há hoje somando as contas. '
        'Separa o que já se moveu do que ainda é previsão.',
    icone: Icons.account_balance_wallet_outlined,
  ),
  resumoMes(
    chave: 'resumo_mes',
    titulo: 'Gastos do mês',
    descricao:
        'Pizza das despesas por categoria, com quanto do mês veio de parcelas '
        'e quanto de lançamentos novos. Passe numa fatia para ver o valor e o '
        'percentual; toque no título para o gráfico completo.',
    icone: Icons.pie_chart_outline,
  ),
  orcamento(
    chave: 'orcamento',
    titulo: 'Orçamento do mês',
    descricao: 'Limites por categoria e quanto já foi gasto no mês.',
    icone: Icons.savings_outlined,
  ),
  faturasCartao(
    chave: 'faturas_cartao',
    titulo: 'Faturas do cartão',
    descricao: 'Próxima fatura de cada cartão, com vencimento e valor.',
    icone: Icons.credit_card_outlined,
  ),
  alertasMetricas(
    chave: 'alertas_metricas',
    titulo: 'Métricas em atenção',
    descricao:
        'Aviso quando um limite está perto de estourar. '
        'Esconder só tira o card: as notificações continuam.',
    icone: Icons.insights_outlined,
  ),
  parcelamentos(
    chave: 'parcelamentos',
    titulo: 'Parcelamentos em aberto',
    descricao: 'Quantas compras parceladas ainda têm parcela a vencer.',
    icone: Icons.view_timeline_outlined,
  ),
  comprasFinalizando(
    chave: 'compras_finalizando',
    titulo: 'Compras que finalizam no mês',
    descricao: 'Parcelamentos cuja última parcela cai no mês atual.',
    icone: Icons.event_available_outlined,
  ),
  vencimentos(
    chave: 'vencimentos',
    titulo: 'Vencimentos de hoje',
    descricao: 'Contas a pagar vencidas e as que vencem hoje.',
    icone: Icons.notifications_active_outlined,
  ),
  lembretes(
    chave: 'lembretes',
    titulo: 'Lembretes',
    descricao: 'Lembretes atrasados e os de hoje.',
    icone: Icons.alarm,
  ),
  despesasFixas(
    chave: 'despesas_fixas',
    titulo: 'Despesas fixas',
    descricao:
        'Atalho para as contas mensais automáticas. '
        'Esconder não para a geração mensal delas.',
    icone: Icons.home_work_outlined,
  );

  const BlocoHome({
    required this.chave,
    required this.titulo,
    required this.descricao,
    required this.icone,
  });

  final String chave;
  final String titulo;
  final String descricao;
  final IconData icone;
}

/// Quais blocos da Home o usuario quer ver.
///
/// Fica em SharedPreferences, nao no banco: e uma preferencia de tela deste
/// aparelho, nao um dado financeiro. Por isso tambem nao entra no sync -- quem
/// usa o celular e o tablet pode querer Homes diferentes.
class PreferenciasHome {
  PreferenciasHome._();

  /// Uma chave por bloco, em vez de uma lista unica com os visiveis.
  ///
  /// Com uma lista, um bloco novo criado depois nasceria ausente da lista
  /// gravada e portanto escondido para todo mundo que ja tivesse salvo alguma
  /// escolha -- uma funcionalidade nova invisivel sem ninguem ter pedido.
  /// Com uma chave por bloco, o que nunca foi tocado simplesmente nao existe
  /// no disco e cai no padrao: visivel.
  static const String _prefixo = 'home_bloco_';

  static Future<Set<BlocoHome>> carregar() async {
    final sp = await SharedPreferences.getInstance();
    return <BlocoHome>{
      for (final bloco in BlocoHome.values)
        if (sp.getBool('$_prefixo${bloco.chave}') ?? true) bloco,
    };
  }

  static Future<void> definir(BlocoHome bloco, bool visivel) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setBool('$_prefixo${bloco.chave}', visivel);
  }

  static Future<void> mostrarTodos() async {
    final sp = await SharedPreferences.getInstance();
    for (final bloco in BlocoHome.values) {
      await sp.setBool('$_prefixo${bloco.chave}', true);
    }
  }
}
