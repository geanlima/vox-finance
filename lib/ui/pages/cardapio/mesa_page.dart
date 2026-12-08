import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/service/mesa/conta_mesa.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';
import 'package:vox_finance/ui/data/models/cartao_credito.dart';
import 'package:vox_finance/ui/data/models/consumo_item.dart';
import 'package:vox_finance/ui/data/models/conta_bancaria.dart';
import 'package:vox_finance/ui/data/models/estabelecimento.dart';
import 'package:vox_finance/ui/data/models/lancamento.dart';
import 'package:vox_finance/ui/data/models/mesa.dart';
import 'package:vox_finance/ui/data/modules/cartoes_credito/cartao_credito_repository.dart';
import 'package:vox_finance/ui/data/modules/contas_bancarias/conta_bancaria_repository.dart';
import 'package:vox_finance/ui/data/modules/produtos/estabelecimento_repository.dart';
import 'package:vox_finance/ui/data/modules/produtos/mesa_repository.dart';
import 'package:vox_finance/ui/data/service/db_service.dart';
import 'package:vox_finance/ui/pages/cardapio/produtos_page.dart';
import 'package:vox_finance/ui/pages/cardapio/widgets/acoes_mesa.dart';
import 'package:vox_finance/ui/pages/home/widgets/lancamento_form_bottom_sheet.dart';

/// Uma conta aberta, enquanto o consumo acontece.
///
/// A tela é feita para ser usada **durante**, de pé, com uma mão: o que
/// importa ver a qualquer momento é quanto já deu e quanto vai sair do bolso
/// do usuário. Por isso o total e o "sua parte" ficam fixos embaixo, e não no
/// fim de uma lista que cresce a noite inteira.
///
/// Mesa fechada abre na mesma tela, só de leitura: o histórico é a mesma
/// informação, e manter uma segunda tela para mostrá-la seria duas telas para
/// a mesma pergunta, que divergem na primeira mudança.
class MesaPage extends StatefulWidget {
  final int idMesa;

  const MesaPage({super.key, required this.idMesa});

  @override
  State<MesaPage> createState() => _MesaPageState();
}

class _MesaPageState extends State<MesaPage> {
  final _repo = MesaRepository();
  final _locaisRepo = EstabelecimentoRepository();
  final _cartaoRepo = CartaoCreditoRepository();
  final _contaRepo = ContaBancariaRepository();
  final _dbService = DbService();

  final _moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');
  final _dataDia = DateFormat('dd/MM/yyyy');

  Mesa? _mesa;
  List<ConsumoItem> _itens = const [];
  ContaDaMesa _conta = const ContaDaMesa(
    subtotal: 0,
    servico: 0,
    total: 0,
    pessoas: 1,
    porPessoa: 0,
  );

  List<CartaoCredito> _cartoes = const [];
  List<ContaBancaria> _contas = const [];

  bool _carregando = true;

  /// Mesa fechada não se edita: os itens e o valor pago são o registro do que
  /// aconteceu, e já existe um lançamento amarrado a eles.
  bool get _somenteLeitura => !(_mesa?.aberta ?? true);

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);

    final mesa = await _repo.porId(widget.idMesa);
    if (mesa == null) {
      if (!mounted) return;
      Navigator.of(context).pop();
      return;
    }

    final itens = await _repo.itens(mesa.id!);
    final cartoes = await _cartaoRepo.getCartoesCredito();
    final contas = await _contaRepo.getContasBancarias();

    if (!mounted) return;
    setState(() {
      _mesa = mesa;
      _itens = itens;
      _conta = calcularConta(
        itens,
        taxaServico: mesa.taxaServico,
        pessoas: mesa.pessoas,
      );
      _cartoes = cartoes;
      _contas = contas;
      _carregando = false;
    });
  }

  /// Recarrega só os itens e a conta.
  ///
  /// Mexer na quantidade é a ação mais repetida da tela; reler cartões e
  /// contas a cada toque no "+" deixaria o botão lento sem necessidade.
  Future<void> _recarregarConta() async {
    final mesa = _mesa;
    if (mesa == null) return;

    final itens = await _repo.itens(mesa.id!);
    if (!mounted) return;
    setState(() {
      _itens = itens;
      _conta = calcularConta(
        itens,
        taxaServico: mesa.taxaServico,
        pessoas: mesa.pessoas,
      );
    });
  }

  void _avisar(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  // ---------- itens ----------

  Future<void> _mudarQuantidade(ConsumoItem item, double nova) async {
    try {
      await _repo.mudarQuantidade(item.id!, nova);
    } on MesaFechadaException catch (e) {
      // Pode acontecer sem erro de uso: o sync fechou a mesa em outro
      // aparelho enquanto esta tela estava aberta. Recarregar deixa a tela
      // contar a verdade, em modo leitura.
      _avisar(e.mensagem);
      await _carregar();
      return;
    }

    await _recarregarConta();
  }

  Future<void> _adicionarDoCardapio() async {
    final mesa = _mesa;
    if (mesa == null) return;

    Estabelecimento? local;
    if (mesa.idEstabelecimento != null) {
      local = await _locaisRepo.porId(mesa.idEstabelecimento!);
    }

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProdutosPage(local: local, mesa: mesa),
      ),
    );

    await _recarregarConta();
  }

  // ---------- ajustes da conta ----------

  Future<void> _mudarPessoas(int pessoas) async {
    final mesa = _mesa;
    if (mesa == null) return;

    if (await mudarPessoasDaMesa(context, _repo, mesa, pessoas)) {
      await _carregar();
    }
  }

  Future<void> _mudarTaxa() async {
    final mesa = _mesa;
    if (mesa == null) return;

    if (await mudarTaxaDaMesa(context, _repo, mesa)) await _carregar();
  }

  Future<void> _renomear() async {
    final mesa = _mesa;
    if (mesa == null) return;

    if (await renomearMesa(context, _repo, mesa)) await _carregar();
  }

  Future<void> _excluir() async {
    final mesa = _mesa;
    if (mesa == null) return;

    final apagou = await excluirMesa(
      context,
      _repo,
      mesa,
      quantosItens: _itens.length,
    );

    if (!apagou || !mounted) return;
    Navigator.of(context).pop(true);
  }

  // ---------- fechamento ----------

  /// Fecha a mesa: escolhe quanto saiu do bolso e gera o lançamento.
  Future<void> _fechar() async {
    final mesa = _mesa;
    if (mesa == null || _itens.isEmpty) return;

    final valor = await _perguntarQuantoPaguei();
    if (valor == null || !mounted) return;

    Lancamento? salvo;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        return LancamentoFormBottomSheet(
          valorInicial: valor,
          descricaoInicial: mesa.nome,
          dataSelecionada: DateTime.now(),
          currency: _moeda,
          dateDiaFormat: _dataDia,
          dbService: _dbService,
          cartoes: _cartoes,
          contas: _contas,
          tipoInicial: TipoMovimento.despesa,
          onSaved: () async {},
          onSavedLancamento: (lanc) => salvo = lanc,
        );
      },
    );

    final lancamento = salvo;
    if (lancamento == null) return;

    final idLancamento = lancamento.id;
    if (idLancamento == null) {
      // Conta parcelada cria vários lançamentos e o formulário não devolve um
      // id único. O lançamento está salvo, mas sem id não há a que amarrar a
      // mesa — e fechá-la sem o vínculo deixaria o extrato órfão. Melhor
      // avisar e manter a mesa aberta, que é o estado honesto.
      _avisar(
        'Lançamento salvo, mas a mesa continua aberta porque a compra foi '
        'dividida em parcelas.',
      );
      return;
    }

    await _repo.fechar(
      idMesa: mesa.id!,
      idLancamento: idLancamento,
      valorPago: lancamento.valor,
    );

    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  /// Pergunta se o usuário pagou a conta toda ou só a parte dele.
  ///
  /// A pergunta existe porque as duas coisas acontecem de verdade: às vezes
  /// cada um paga o seu, às vezes um paga tudo e cobra depois. Adivinhar erra
  /// metade das vezes, e o valor errado entra no financeiro.
  Future<double?> _perguntarQuantoPaguei() async {
    if (!_conta.dividida) return _conta.total;

    return showDialog<double>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;

        return AlertDialog(
          title: const Text('Quanto você pagou?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'A conta deu ${_moeda.format(_conta.total)} para '
                '${contar(_conta.pessoas, 'pessoa', 'pessoas')}.',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(_conta.porPessoa),
                child: Text('Minha parte · ${_moeda.format(_conta.porPessoa)}'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(_conta.total),
                child: Text('A conta toda · ${_moeda.format(_conta.total)}'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
          ],
        );
      },
    );
  }

  // ---------- tela ----------

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mesa = _mesa;

    return Scaffold(
      appBar: AppBar(
        title: Text(mesa?.nome ?? 'Mesa'),
        actions: [
          if (_somenteLeitura)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: Center(child: Text('Fechada')),
            ),
          if (!_somenteLeitura) ...[
            IconButton(
              tooltip: 'Adicionar do cardápio',
              onPressed: _carregando ? null : _adicionarDoCardapio,
              icon: const Icon(Icons.add_shopping_cart_outlined),
            ),
              PopupMenuButton<String>(
              onSelected: (opcao) {
                if (opcao == 'renomear') _renomear();
                if (opcao == 'taxa') _mudarTaxa();
                if (opcao == 'descartar') _excluir();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'renomear', child: Text('Renomear')),
                PopupMenuItem(value: 'taxa', child: Text('Taxa de serviço')),
                PopupMenuItem(
                  value: 'descartar',
                  child: Text('Excluir mesa'),
                ),
              ],
            ),
          ],
        ],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _cabecalho(cs),
                Expanded(child: _lista(cs)),
              ],
            ),
      bottomNavigationBar: _carregando ? null : _barra(cs),
    );
  }

  Widget _cabecalho(ColorScheme cs) {
    final mesa = _mesa!;
    final tt = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      color: cs.surfaceContainerHigh,
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Dividir por',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
                Text(
                  contar(mesa.pessoas, 'pessoa', 'pessoas'),
                  style: tt.titleMedium,
                ),
                if (mesa.taxaServico > 0)
                  Text(
                    'Serviço de ${mesa.taxaServico.toStringAsFixed(0)}%',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (!_somenteLeitura) ...[
            IconButton(
              tooltip: 'Uma pessoa menos',
              onPressed: mesa.pessoas <= 1
                  ? null
                  : () => _mudarPessoas(mesa.pessoas - 1),
              icon: const Icon(Icons.person_remove_outlined),
            ),
            IconButton(
              tooltip: 'Uma pessoa mais',
              onPressed: () => _mudarPessoas(mesa.pessoas + 1),
              icon: const Icon(Icons.person_add_outlined),
            ),
          ],
        ],
      ),
    );
  }

  Widget _lista(ColorScheme cs) {
    if (_itens.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.receipt_long_outlined,
                size: 48,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                'Nada anotado nesta mesa ainda.',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                _somenteLeitura
                    ? 'Esta mesa foi fechada sem itens anotados.'
                    : 'Toque no carrinho, no alto, para pegar itens do '
                          'cardápio.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: _itens.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) => _linha(_itens[i], cs),
    );
  }

  Widget _linha(ConsumoItem item, ColorScheme cs) {
    final tt = Theme.of(context).textTheme;
    final inteiro = item.quantidade == item.quantidade.roundToDouble();
    final qtd = inteiro
        ? item.quantidade.toStringAsFixed(0)
        : item.quantidade.toStringAsFixed(1);

    return ListTile(
      title: Text(item.nome),
      subtitle: Text(
        '$qtd x ${_moeda.format(item.precoUnitario)}',
        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_moeda.format(item.total), style: tt.titleSmall),
          if (!_somenteLeitura) ...[
            IconButton(
              tooltip: 'Uma unidade menos',
              onPressed: () => _mudarQuantidade(item, item.quantidade - 1),
              icon: const Icon(Icons.remove_circle_outline),
            ),
            IconButton(
              tooltip: 'Uma unidade mais',
              onPressed: () => _mudarQuantidade(item, item.quantidade + 1),
              icon: const Icon(Icons.add_circle_outline),
            ),
          ],
        ],
      ),
    );
  }

  Widget _barra(ColorScheme cs) {
    final tt = Theme.of(context).textTheme;

    return SafeArea(
      child: Material(
        color: cs.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_conta.temServico)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Consumo ${_moeda.format(_conta.subtotal)}',
                        style: tt.bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                      Text(
                        '+ serviço ${_moeda.format(_conta.servico)}',
                        style: tt.bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_moeda.format(_conta.total), style: tt.titleLarge),
                        Text(
                          _conta.dividida
                              ? 'Sua parte: ${_moeda.format(_conta.porPessoa)}'
                              : contar(_itens.length, 'item', 'itens'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall?.copyWith(
                            color: _conta.dividida
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_somenteLeitura)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _moeda.format(_mesa?.valorPago ?? _conta.total),
                          style: tt.titleMedium?.copyWith(color: cs.primary),
                        ),
                        Text(
                          'você pagou',
                          style: tt.labelSmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    )
                  else
                    FilledButton.icon(
                      onPressed: _itens.isEmpty ? null : _fechar,
                      icon: const Icon(Icons.playlist_add_check),
                      label: const Text('Fechar'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
