import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';
import 'package:vox_finance/ui/data/models/estabelecimento.dart';
import 'package:vox_finance/ui/data/models/mesa.dart';
import 'package:vox_finance/ui/data/modules/produtos/estabelecimento_repository.dart';
import 'package:vox_finance/ui/data/modules/produtos/mesa_repository.dart';
import 'package:vox_finance/ui/pages/cardapio/mesa_page.dart';
import 'package:vox_finance/ui/pages/cardapio/widgets/acoes_mesa.dart';
import 'package:vox_finance/ui/widgets/app_drawer.dart';

/// As contas abertas e o histórico de quanto o usuário pagou em cada uma.
class MesasPage extends StatefulWidget {
  /// Quando vem preenchido, a tela mostra só as mesas daquele local — é o
  /// histórico do lugar, aberto de dentro de Locais.
  ///
  /// Nulo é tudo, que é como o menu lateral abre.
  final Estabelecimento? local;

  const MesasPage({super.key, this.local});

  static const routeName = '/mesas';

  @override
  State<MesasPage> createState() => _MesasPageState();
}

class _MesasPageState extends State<MesasPage> {
  final _repo = MesaRepository();
  final _locaisRepo = EstabelecimentoRepository();

  final _moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');
  final _dataHora = DateFormat('dd/MM/yyyy HH:mm');

  List<MesaComConta> _abertas = const [];
  List<MesaComConta> _fechadas = const [];
  List<Estabelecimento> _locais = const [];

  bool _carregando = true;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);

    final abertas = await _repo.abertas(idEstabelecimento: widget.local?.id);
    final fechadas = await _repo.fechadas(
      idEstabelecimento: widget.local?.id,
    );
    final locais = await _locaisRepo.listar();

    if (!mounted) return;
    setState(() {
      _abertas = abertas;
      _fechadas = fechadas;
      _locais = locais;
      _carregando = false;
    });
  }

  Future<void> _abrirMesa(Mesa mesa) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MesaPage(idMesa: mesa.id!)),
    );
    await _carregar();
  }

  /// Abre uma mesa nova e vai direto para ela.
  ///
  /// Sem tela de cadastro: a mesa nasce com nome sugerido e o usuário já cai
  /// onde vai anotar. Renomear e dividir ficam no caminho, não antes dele —
  /// quem está pedindo a primeira cerveja não quer preencher formulário.
  Future<void> _novaMesa() async {
    final escolha = await showDialog<_NovaMesa>(
      context: context,
      builder: (_) => _NovaMesaDialog(
        locais: _locais,
        fixo: widget.local,
      ),
    );
    if (escolha == null) return;

    final agora = DateTime.now();
    final mesa = Mesa(
      nome: escolha.nome,
      idEstabelecimento: escolha.idEstabelecimento,
      criadoEm: agora,
      atualizadoEm: agora,
    );
    final id = await _repo.salvar(mesa);

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MesaPage(idMesa: id)),
    );
    await _carregar();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.local == null ? 'Mesas' : 'Mesas: ${widget.local!.nome}',
        ),
      ),
      // Sem gaveta quando é o histórico de um local: a tela foi empilhada em
      // cima de Locais, e o lugar do botão ali é a seta de voltar.
      drawer: widget.local != null
          ? null
          : const AppDrawer(currentRoute: MesasPage.routeName),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _novaMesa,
        icon: const Icon(Icons.add),
        label: const Text('Abrir mesa'),
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _carregar,
              child: ListView(
                padding: listViewPaddingWithBottomInset(
                  context,
                  const EdgeInsets.only(bottom: 8),
                ),
                children: [
                  if (_abertas.isEmpty && _fechadas.isEmpty) _vazio(cs),
                  if (_abertas.isNotEmpty) ...[
                    _titulo('Abertas', cs),
                    for (final m in _abertas) _cardAberta(m, cs),
                  ],
                  if (_fechadas.isNotEmpty) ...[
                    _titulo('Fechadas', cs),
                    for (final m in _fechadas) _cardFechada(m, cs),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _titulo(String texto, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        texto.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: cs.onSurfaceVariant,
          letterSpacing: 1,
        ),
      ),
    );
  }

  Widget _vazio(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
      child: Column(
        children: [
          Icon(Icons.table_restaurant_outlined,
              size: 48, color: cs.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            'Nenhuma mesa ainda.',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Abra uma mesa para anotar o consumo aos poucos e ver o total e '
            'a sua parte na hora de pagar.',
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _cardAberta(MesaComConta m, ColorScheme cs) {
    final tt = Theme.of(context).textTheme;
    final conta = m.conta;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        onTap: () => _abrirMesa(m.mesa),
        leading: CircleAvatar(
          backgroundColor: cs.primaryContainer,
          child: Icon(Icons.local_bar_outlined, color: cs.onPrimaryContainer),
        ),
        title: Text(m.mesa.nome),
        subtitle: Text(
          [
            if (m.mesa.nomeEstabelecimento != null)
              m.mesa.nomeEstabelecimento!,
            contar(m.quantosItens, 'item', 'itens'),
            if (conta.dividida)
              'sua parte ${_moeda.format(conta.porPessoa)}',
          ].join(' · '),
          maxLines: 2,
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_moeda.format(conta.total), style: tt.titleMedium),
            _menu(m),
          ],
        ),
      ),
    );
  }

  /// Editar e excluir sem precisar entrar na mesa.
  ///
  /// Só em mesa aberta: a fechada está paga e lançada, e o que ela mostra é
  /// registro do que aconteceu.
  Widget _menu(MesaComConta m) {
    return PopupMenuButton<String>(
      onSelected: (opcao) async {
        final mudou = switch (opcao) {
          'renomear' => await renomearMesa(context, _repo, m.mesa),
          'taxa' => await mudarTaxaDaMesa(context, _repo, m.mesa),
          'excluir' => await excluirMesa(
            context,
            _repo,
            m.mesa,
            quantosItens: m.quantosItens,
          ),
          _ => false,
        };

        if (mudou) await _carregar();
      },
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: 'renomear',
          child: ListTile(
            dense: true,
            leading: Icon(Icons.edit_outlined),
            title: Text('Renomear'),
          ),
        ),
        PopupMenuItem(
          value: 'taxa',
          child: ListTile(
            dense: true,
            leading: Icon(Icons.percent),
            title: Text('Taxa de serviço'),
          ),
        ),
        PopupMenuItem(
          value: 'excluir',
          child: ListTile(
            dense: true,
            leading: Icon(Icons.delete_outline),
            title: Text('Excluir mesa'),
          ),
        ),
      ],
    );
  }

  Widget _cardFechada(MesaComConta m, ColorScheme cs) {
    final tt = Theme.of(context).textTheme;
    final pago = m.mesa.valorPago;
    final fechado = m.mesa.fechadoEm;

    return ListTile(
      onTap: () => _abrirMesa(m.mesa),
      leading: Icon(Icons.check_circle_outline, color: cs.onSurfaceVariant),
      title: Text(m.mesa.nome),
      subtitle: Text(
        [
          if (fechado != null) _dataHora.format(fechado),
          contar(m.quantosItens, 'item', 'itens'),
          if (m.mesa.pessoas > 1) 'entre ${m.mesa.pessoas}',
        ].join(' · '),
        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      ),
      trailing: pago == null
          ? null
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_moeda.format(pago), style: tt.titleSmall),
                Text(
                  'você pagou',
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
    );
  }
}

/// O que o usuário escolheu ao abrir uma mesa.
class _NovaMesa {
  final String nome;
  final int? idEstabelecimento;

  const _NovaMesa({required this.nome, this.idEstabelecimento});
}

class _NovaMesaDialog extends StatefulWidget {
  final List<Estabelecimento> locais;

  /// Local já decidido pela tela que abriu o diálogo. Quando existe, não há o
  /// que escolher: a mesa é daquele lugar.
  final Estabelecimento? fixo;

  const _NovaMesaDialog({required this.locais, this.fixo});

  @override
  State<_NovaMesaDialog> createState() => _NovaMesaDialogState();
}

class _NovaMesaDialogState extends State<_NovaMesaDialog> {
  late final TextEditingController _nomeCtrl;
  int? _idLocal;

  /// O usuário mexeu no nome? Enquanto não mexeu, escolher o local renomeia a
  /// mesa para o nome do lugar — que é o nome que ele daria de todo jeito.
  bool _nomeTocado = false;

  @override
  void initState() {
    super.initState();
    _idLocal = widget.fixo?.id;
    _nomeCtrl = TextEditingController(
      text: widget.fixo?.nome ?? _sugestaoPorData(),
    );
  }

  @override
  void dispose() {
    _nomeCtrl.dispose();
    super.dispose();
  }

  String _sugestaoPorData() {
    final hoje = DateTime.now();
    return 'Mesa de ${DateFormat('dd/MM').format(hoje)}';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Abrir mesa'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nomeCtrl,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => _nomeTocado = true,
            decoration: const InputDecoration(
              labelText: 'Nome',
              border: OutlineInputBorder(),
            ),
          ),
          if (widget.fixo == null && widget.locais.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: _idLocal,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Local (opcional)',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Sem local'),
                ),
                for (final l in widget.locais)
                  DropdownMenuItem<int?>(value: l.id, child: Text(l.nome)),
              ],
              onChanged: (valor) {
                setState(() {
                  _idLocal = valor;
                  if (!_nomeTocado && valor != null) {
                    _nomeCtrl.text = widget.locais
                        .firstWhere((l) => l.id == valor)
                        .nome;
                  }
                });
              },
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final nome = _nomeCtrl.text.trim();
            if (nome.isEmpty) return;
            Navigator.of(context).pop(
              _NovaMesa(nome: nome, idEstabelecimento: _idLocal),
            );
          },
          child: const Text('Abrir'),
        ),
      ],
    );
  }
}
