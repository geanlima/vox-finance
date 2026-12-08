// ignore_for_file: unnecessary_null_comparison

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/enum/forma_pagamento.dart';
import 'package:vox_finance/ui/core/service/regra_cartao_parcelado_service.dart';
import 'package:vox_finance/ui/core/service/regra_outra_compra_parcelada_service.dart';

import 'package:vox_finance/ui/data/models/lancamento.dart';
import 'package:vox_finance/ui/data/modules/contas_pagar/conta_pagar_repository.dart';
import 'package:vox_finance/ui/data/modules/lancamentos/lancamento_repository.dart';
import 'package:vox_finance/ui/pages/lancamento/lancamento_form_result.dart';
import 'package:vox_finance/ui/pages/lancamento_futuro/lancamento_futuro_form.dart';
import 'package:vox_finance/ui/pages/lancamento_futuro/widgets/lancamento_futuro_tile.dart';
import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/widgets/vox_empty_state.dart';
import 'package:vox_finance/ui/core/theme/app_theme.dart';

class LancamentosFuturosPage extends StatefulWidget {
  const LancamentosFuturosPage({super.key});

  /// O nome da rota, declarado aqui e nao escrito a mao em quem navega.
  ///
  /// Esta pagina ficou fora do mapa de rotas de `main_v1.dart` enquanto a
  /// Home a chamava por uma string literal: sem `onUnknownRoute`, o
  /// `pushNamed` derrubava a rota atual e nao punha nada no lugar -- tela
  /// preta ate fechar o app.
  static const routeName = '/lancamentos-futuros';

  @override
  State<LancamentosFuturosPage> createState() => _LancamentosFuturosPageState();
}

class _LancamentosFuturosPageState extends State<LancamentosFuturosPage> {
  final LancamentoRepository _repositoryLancamento = LancamentoRepository();

  // ✅ nome mais claro
  final ContaPagarRepository _contaPagarRepository = ContaPagarRepository();

  // 🔹 Aqui só vamos usar a regra "outra compra" (que também sincroniza conta_pagar)
  late final RegraOutraCompraParceladaService _regraOutraCompra;

  // (essa regra é usada só para GERAR parcelas na inclusão)
  late final RegraCartaoParceladoService _regraCartaoParcelado;

  final _currency = NumberFormat.simpleCurrency(locale: 'pt_BR');

  late Future<List<Lancamento>> _futureLancamentos;
  late Future<double> _futureTotal;

  @override
  void initState() {
    super.initState();

    _regraOutraCompra = RegraOutraCompraParceladaService(
      lancRepo: _repositoryLancamento,
      contaPagarRepo: _contaPagarRepository,
    );

    _regraCartaoParcelado = RegraCartaoParceladoService(
      lancRepo: _repositoryLancamento,
    );

    _carregarDados();
  }

  Future<void> _carregarDados() async {
    final hoje = DateTime.now();

    // último dia do mês atual
    final fimDoMes = DateTime(
      hoje.year,
      hoje.month + 1,
      1,
    ).subtract(const Duration(days: 1));

    setState(() {
      _futureLancamentos = _repositoryLancamento.getFuturosAte(fimDoMes);
      _futureTotal = _repositoryLancamento.getTotalFuturosAte(fimDoMes);
    });
  }

  // ============================================================
  //  MARCAR LANÇAMENTO FUTURO COMO PAGO  (e sincronizar conta_pagar)
  // ============================================================
  Future<void> _marcarComoPago(Lancamento lanc, bool pago) async {
    if (lanc.id == null) return;

    final bool ehCartaoCredito =
        lanc.formaPagamento == FormaPagamento.credito && lanc.idCartao != null;

    // 1) PAGAMENTO DE FATURA DO CARTÃO
    if (ehCartaoCredito && lanc.pagamentoFatura) {
      // 1.1 Marca o lançamento da fatura como pago
      await _repositoryLancamento.marcarComoPago(lanc.id!, pago);

      // 1.2 Marca todas as contas a pagar que pertencem à fatura
      if (lanc.idCartao != null && lanc.dataHora != null) {
        await _contaPagarRepository.marcarComoPagoPorCartaoEVencimento(
          idCartao: lanc.idCartao!,
          dataVencimento: lanc.dataHora,
          pago: pago,
        );
      }
    }
    // 2) OUTRA COMPRA / PARCELA NORMAL (boleto, PIX, débito etc.)
    else {
      await _regraOutraCompra.marcarLancamentoComoPagoSincronizado(lanc, pago);
    }

    // 3) RECARREGA LISTA
    await _carregarDados();
  }

  Future<void> _novoLancamentoFuturo() async {
    final hoje = DateTime.now();
    final dataInicial = DateTime(hoje.year, hoje.month, hoje.day);

    final result = await Navigator.push<LancamentoFormResult>(
      context,
      MaterialPageRoute(
        builder:
            (_) => LancamentoFormPage(dataInicial: dataInicial, isFuturo: true),
      ),
    );

    if (result == null) return;

    final base = result.lancamentoBase;
    final qtd = result.qtdParcelas;

    if (qtd <= 1) {
      // Lançamento simples
      await _repositoryLancamento.salvar(base);
    } else {
      // Parcelado
      if (base.formaPagamento == FormaPagamento.credito &&
          base.idCartao != null) {
        await _regraCartaoParcelado.processarCompraParcelada(
          compraBase: base,
          qtdParcelas: qtd,
        );
      } else {
        await _regraOutraCompra.criarParcelasNaoPagas(base, qtd);
      }
    }

    await _carregarDados();
  }

  Future<void> _editarLancamento(Lancamento lanc) async {
    final resultado = await Navigator.push<LancamentoFormResult>(
      context,
      MaterialPageRoute(
        builder:
            (_) => LancamentoFormPage(
              lancamento: lanc,
              isFuturo: lanc.dataHora.isAfter(DateTime.now()),
            ),
      ),
    );

    if (resultado != null) {
      await _repositoryLancamento.salvar(resultado.lancamentoBase);
      await _carregarDados();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lançamentos Futuros'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _novoLancamentoFuturo,
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          // Cabeçalho com total
          Padding(
            padding: const EdgeInsets.all(16),
            child: FutureBuilder<double>(
              future: _futureTotal,
              builder: (context, snapshot) {
                final total = snapshot.data ?? 0;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Total até fim do mês:',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      _currency.format(total),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: total >= 0 ? VoxCores.of(context).receita : Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const Divider(height: 1),

          // Lista
          Expanded(
            child: FutureBuilder<List<Lancamento>>(
              future: _futureLancamentos,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Text('Erro ao carregar: ${snapshot.error}'),
                  );
                }

                final itens = snapshot.data ?? [];

                if (itens.isEmpty) {
                  return Center(
                    child: VoxEmptyState(
                      icone: Icons.event_outlined,
                      titulo: 'Nada previsto até o fim do mês',
                      descricao: 'Agende um lançamento que você já sabe '
                          'que vem, e ele aparece aqui antes de acontecer.',
                      rotuloAcao: 'Agendar lançamento',
                      onAcao: _novoLancamentoFuturo,
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: _carregarDados,
                  child: ListView.separated(
      padding: EdgeInsets.only(bottom: listScrollBottomInset(context)),
                    itemCount: itens.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final lanc = itens[index];
                      return LancamentoFuturoTile(
                        lancamento: lanc,
                        onAlterarPago: (pago) => _marcarComoPago(lanc, pago),
                        onTap: () => _editarLancamento(lanc),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
