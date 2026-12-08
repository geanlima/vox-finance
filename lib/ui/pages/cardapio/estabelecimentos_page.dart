import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';
import 'package:vox_finance/ui/data/models/estabelecimento.dart';
import 'package:vox_finance/ui/data/modules/produtos/estabelecimento_repository.dart';
import 'package:vox_finance/ui/data/modules/produtos/produto_repository.dart';
import 'package:vox_finance/ui/pages/cardapio/cardapio_captura_page.dart';
import 'package:vox_finance/ui/pages/cardapio/mesas_page.dart';
import 'package:vox_finance/ui/pages/cardapio/produtos_page.dart';
import 'package:vox_finance/ui/widgets/app_drawer.dart';

/// Os lugares onde se consome, cada um com o seu cardápio.
///
/// O cadastro existe para o lugar poder nascer **antes** do cardápio: é daqui
/// que sai o "importar cardápio deste local". Enquanto o lugar era só um
/// texto digitado a cada foto, um acento a menos na segunda vez partia o
/// catálogo do mesmo bar em dois.
class EstabelecimentosPage extends StatefulWidget {
  const EstabelecimentosPage({super.key});

  static const routeName = '/locais';

  @override
  State<EstabelecimentosPage> createState() => _EstabelecimentosPageState();
}

class _EstabelecimentosPageState extends State<EstabelecimentosPage> {
  final _repo = EstabelecimentoRepository();
  final _produtoRepo = ProdutoRepository();

  final _moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');
  final _dataDia = DateFormat('dd/MM/yyyy');

  List<EstabelecimentoComContagem> _locais = const [];

  /// Quantos produtos ficaram sem local.
  int _semLocal = 0;

  bool _carregando = true;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);
    final locais = await _repo.listarComContagem();
    final soltos = await _produtoRepo.contarSemLocal();
    if (!mounted) return;
    setState(() {
      _locais = locais;
      _semLocal = soltos;
      _carregando = false;
    });
  }

  /// Abre o cardápio dos produtos que não estão em local nenhum.
  Future<void> _abrirSemLocal() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ProdutosPage(semLocal: true)),
    );
    await _carregar();
  }

  void _avisar(String mensagem) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(mensagem)));
  }

  /// Cadastra ou edita um local. Devolve o local gravado.
  Future<Estabelecimento?> _formulario({Estabelecimento? existente}) async {
    final nomeCtrl = TextEditingController(text: existente?.nome ?? '');
    final obsCtrl = TextEditingController(text: existente?.observacao ?? '');

    final confirmou = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final insets = MediaQuery.of(ctx).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + insets),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                existente == null ? 'Novo local' : 'Editar local',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: nomeCtrl,
                autofocus: existente == null,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nome do local',
                  hintText: 'Barraca Mar e Sol',
                  prefixIcon: Icon(Icons.storefront_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: obsCtrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Observação (opcional)',
                  hintText: 'Praia do Futuro, barraca da frente',
                  prefixIcon: Icon(Icons.notes_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Salvar'),
              ),
            ],
          ),
        );
      },
    );

    final nome = nomeCtrl.text.trim();
    final observacao = obsCtrl.text.trim();
    nomeCtrl.dispose();
    obsCtrl.dispose();

    if (confirmou != true) return null;

    if (nome.isEmpty) {
      _avisar('O local precisa de um nome.');
      return null;
    }

    // Nome repetido volta para o cadastro que já existe em vez de criar outro:
    // é esse desvio que mantém um cardápio só por lugar.
    final homonimo = await _repo.porNome(nome);
    if (homonimo != null && homonimo.id != existente?.id) {
      _avisar('Já existe um local chamado "${homonimo.nome}".');
      return homonimo;
    }

    final agora = DateTime.now();
    final local = existente == null
        ? Estabelecimento(
            nome: nome,
            observacao: observacao.isEmpty ? null : observacao,
            criadoEm: agora,
            atualizadoEm: agora,
          )
        : existente.copyWith(
            nome: nome,
            observacao: observacao.isEmpty ? null : observacao,
            atualizadoEm: agora,
          );

    await _repo.salvar(local);
    await _carregar();
    return local;
  }

  Future<void> _excluir(EstabelecimentoComContagem item) async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir local'),
        content: Text(
          [
            'Excluir "${item.local.nome}"?',
            if (item.produtos > 0)
              'Os ${contar(item.produtos, 'produto', 'produtos')} dele '
                  'continuam no catálogo, só ficam sem local.',
            // O usuário precisa saber que o histórico não é apagado: é
            // justamente o que ele teme ao tocar em Excluir.
            if (item.temHistorico)
              'As ${contar(item.mesas, 'mesa', 'mesas')} e os lançamentos '
                  'delas continuam no histórico, sem o local.',
          ].join(' '),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirmou != true || item.local.id == null) return;
    await _repo.deletar(item.local.id!);
    await _carregar();
  }

  /// Lê um cardápio para o local e, se gravou algo, abre o cardápio dele.
  ///
  /// Seguir direto é o caminho inteiro do usuário: ele importa para **usar** —
  /// marcar o que consumiu e anotar na mesa. Parar na lista de locais o
  /// obrigaria a tocar no mesmo local outra vez para chegar onde já estava
  /// indo.
  Future<void> _importarCardapio(Estabelecimento local) async {
    final salvou = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) => CardapioCapturaPage(local: local),
      ),
    );
    if (salvou != true || !mounted) return;

    await _abrirCardapio(local);
  }

  /// Abre o histórico de mesas do local, onde também se abre uma nova.
  Future<void> _abrirMesas(Estabelecimento local) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MesasPage(local: local)),
    );
    await _carregar();
  }

  Future<void> _abrirCardapio(Estabelecimento local) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => ProdutosPage(local: local)),
    );
    await _carregar();
  }

  Future<void> _novoLocalEImportar() async {
    final local = await _formulario();
    if (local == null || !mounted) return;
    await _importarCardapio(local);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Locais e cardápios')),
      drawer: const AppDrawer(currentRoute: EstabelecimentosPage.routeName),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _novoLocalEImportar,
        icon: const Icon(Icons.add_business_outlined),
        label: const Text('Novo local'),
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          // Só está vazio de verdade quando não há local nem produto solto:
          // com produto solto e nenhum local, a tela do "nada aqui" esconderia
          // justamente o que precisa ser arrumado.
          : _locais.isEmpty && _semLocal == 0
              ? _vazio(cs)
              : _lista(cs),
    );
  }

  /// A porta para os produtos que não estão em local nenhum.
  ///
  /// Fica no fim da lista, e só aparece quando existem: é arrumação
  /// pendente, não um lugar de verdade.
  Widget _linhaSemLocal(ColorScheme cs, TextTheme tt) {
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: cs.surfaceContainerHighest,
        child: Icon(Icons.help_outline, color: cs.onSurfaceVariant),
      ),
      title: const Text('Sem local'),
      subtitle: Text(
        '${contar(_semLocal, 'produto', 'produtos')} que não estão em lugar '
        'nenhum. Abra para corrigir.',
        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      ),
      onTap: _abrirSemLocal,
    );
  }

  Widget _vazio(ColorScheme cs) {
    final tt = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.storefront_outlined, size: 64, color: cs.primary),
            const SizedBox(height: 16),
            Text('Nenhum local cadastrado', style: tt.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Cadastre a barraca, o bar ou o restaurante e importe o '
              'cardápio dele por foto.',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _lista(ColorScheme cs) {
    final tt = Theme.of(context).textTheme;

    return ListView.separated(
      padding: listViewPaddingWithBottomInset(
        context,
        const EdgeInsets.symmetric(vertical: 8),
      ),
      itemCount: _locais.length + (_semLocal > 0 ? 1 : 0),
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        if (i == _locais.length) return _linhaSemLocal(cs, tt);

        final item = _locais[i];
        final vazio = item.produtos == 0;

        return ListTile(
          leading: CircleAvatar(
            backgroundColor: cs.secondaryContainer,
            child: Icon(Icons.storefront_outlined,
                color: cs.onSecondaryContainer),
          ),
          title: Text(item.local.nome),
          subtitle: Text(
            [
              vazio
                  ? 'Sem cardápio ainda'
                  : contar(item.produtos, 'produto', 'produtos'),
              // O histórico fica aqui, e não numa tela à parte, porque é o que
              // responde "vale a pena voltar nesse lugar?" sem mais um toque.
              if (item.temHistorico)
                '${contar(item.mesas, 'mesa', 'mesas')}, '
                    '${_moeda.format(item.totalPago)} pagos',
              if (item.ultimaVisita != null)
                'última em ${_dataDia.format(item.ultimaVisita!)}',
              if (item.local.observacao?.trim().isNotEmpty ?? false)
                item.local.observacao!.trim(),
            ].join(' • '),
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          onTap: () => vazio
              ? _importarCardapio(item.local)
              : _abrirCardapio(item.local),
          trailing: PopupMenuButton<String>(
            onSelected: (opcao) {
              switch (opcao) {
                case 'importar':
                  _importarCardapio(item.local);
                case 'abrir':
                  _abrirCardapio(item.local);
                case 'mesas':
                  _abrirMesas(item.local);
                case 'editar':
                  _formulario(existente: item.local);
                case 'excluir':
                  _excluir(item);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'importar',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.photo_camera_outlined),
                  title: Text('Importar cardápio'),
                ),
              ),
              if (!vazio)
                const PopupMenuItem(
                  value: 'abrir',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.restaurant_menu),
                    title: Text('Ver cardápio'),
                  ),
                ),
              const PopupMenuItem(
                value: 'mesas',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.table_restaurant_outlined),
                  title: Text('Mesas deste local'),
                ),
              ),
              const PopupMenuItem(
                value: 'editar',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.edit_outlined),
                  title: Text('Editar local'),
                ),
              ),
              const PopupMenuItem(
                value: 'excluir',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.delete_outline),
                  title: Text('Excluir local'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
