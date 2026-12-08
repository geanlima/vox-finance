import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/utils/currency_input_formatter.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';
import 'package:vox_finance/ui/data/models/consumo_item.dart';
import 'package:vox_finance/ui/data/models/estabelecimento.dart';
import 'package:vox_finance/ui/data/models/mesa.dart';
import 'package:vox_finance/ui/data/models/produto.dart';
import 'package:vox_finance/ui/data/modules/produtos/consumo_item_repository.dart';
import 'package:vox_finance/ui/data/modules/produtos/estabelecimento_repository.dart';
import 'package:vox_finance/ui/data/modules/produtos/mesa_repository.dart';
import 'package:vox_finance/ui/data/modules/produtos/produto_repository.dart';
import 'package:vox_finance/ui/pages/cardapio/cardapio_captura_page.dart';
import 'package:vox_finance/ui/pages/cardapio/contas_consumidas_page.dart';
import 'package:vox_finance/ui/pages/cardapio/mesa_page.dart';
import 'package:vox_finance/ui/widgets/app_drawer.dart';

/// O catálogo lido dos cardápios, e a montagem da conta a partir dele.
///
/// O que é marcado aqui vai para uma **mesa**, não direto para um lançamento.
/// A diferença importa: o consumo acontece aos poucos, e empurrar o
/// formulário de lançamento a cada rodada obrigava o usuário a fechar a conta
/// antes de ela ter acabado. A mesa acumula; o lançamento sai uma vez, no
/// fim, já com a parte que cabe a ele.
class ProdutosPage extends StatefulWidget {
  /// Quando vem preenchido, a tela mostra só o cardápio daquele local.
  ///
  /// Nulo é o catálogo inteiro, que é como o menu lateral abre.
  final Estabelecimento? local;

  /// Quando vem preenchido, o que for marcado é lançado nessa mesa e a tela
  /// volta — é o caminho de "adicionar do cardápio" dentro de uma mesa.
  ///
  /// Nulo é a entrada pelo menu: aí a tela pergunta em qual mesa anotar.
  final Mesa? mesa;

  /// Mostra só os produtos que não estão em local nenhum.
  ///
  /// Existe para eles não ficarem invisíveis: a entrada do cardápio agora é
  /// sempre por local, e sem esta porta um produto importado sem lugar não
  /// teria mais tela onde aparecer — nem para ser corrigido.
  final bool semLocal;

  const ProdutosPage({
    super.key,
    this.local,
    this.mesa,
    this.semLocal = false,
  });

  static const routeName = '/produtos';

  @override
  State<ProdutosPage> createState() => _ProdutosPageState();
}

class _ProdutosPageState extends State<ProdutosPage> {
  final _repo = ProdutoRepository();
  final _itensRepo = ConsumoItemRepository();
  final _mesaRepo = MesaRepository();
  final _locaisRepo = EstabelecimentoRepository();
  final _buscaCtrl = TextEditingController();

  final _moeda = NumberFormat.simpleCurrency(locale: 'pt_BR');

  List<Produto> _produtos = const [];
  List<Estabelecimento> _locais = const [];

  /// Quantas unidades de cada produto entram na conta, por `produtos.id`.
  final Map<int, int> _quantidades = {};

  bool _carregando = true;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _buscaCtrl.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);

    // Itens cujo lançamento o usuário já apagou em outra tela não têm mais
    // dono; limpar na abertura evita que eles subam no sync para sempre.
    await _itensRepo.limparOrfaos();

    final locais = await _locaisRepo.listar();
    final produtos = await _repo.listar(
      busca: _buscaCtrl.text,
      idEstabelecimento: widget.local?.id,
      semLocal: widget.semLocal,
    );

    if (!mounted) return;
    setState(() {
      _produtos = produtos;
      _locais = locais;
      _carregando = false;
    });
  }

  /// Recarrega só o catálogo.
  ///
  /// A busca dispara a cada tecla: varrer itens órfãos a cada letra digitada
  /// deixaria o campo travado no celular.
  Future<void> _recarregarLista() async {
    final produtos = await _repo.listar(
      busca: _buscaCtrl.text,
      idEstabelecimento: widget.local?.id,
      semLocal: widget.semLocal,
    );
    if (!mounted) return;
    setState(() => _produtos = produtos);
  }

  // ---------- conta em montagem ----------

  int get _unidadesNaConta =>
      _quantidades.values.fold(0, (soma, q) => soma + q);

  double get _totalDaConta {
    var total = 0.0;
    for (final produto in _produtos) {
      final qtd = _quantidades[produto.id] ?? 0;
      total += produto.preco * qtd;
    }
    return total;
  }

  void _mudarQuantidade(Produto produto, int delta) {
    final id = produto.id;
    if (id == null) return;

    setState(() {
      final nova = (_quantidades[id] ?? 0) + delta;
      if (nova <= 0) {
        _quantidades.remove(id);
      } else {
        _quantidades[id] = nova;
      }
    });
  }

  void _limparConta() => setState(_quantidades.clear);

  /// Nome sugerido para uma mesa aberta a partir do que está marcado.
  ///
  /// O lugar é o melhor nome ("Pizzaria do João" diz mais depois que
  /// "Mussarela, Refrigerante"); só quando ele falta o nome cai nos itens.
  String _descricaoSugerida(List<Produto> selecionados) {
    final lugares = selecionados
        .map((p) => p.nomeEstabelecimento?.trim() ?? '')
        .where((l) => l.isNotEmpty)
        .toSet();

    if (lugares.length == 1) return lugares.first;

    final nomes = selecionados.map((p) => p.nome).take(2).join(', ');
    if (selecionados.length > 2) return '$nomes e mais';
    return nomes.isEmpty ? 'Conta' : nomes;
  }

  /// Leva o que está marcado para uma mesa.
  ///
  /// Se a tela foi aberta de dentro de uma mesa, é nela. Senão, pergunta —
  /// porque anotar na mesa errada é o tipo de erro que só aparece na hora de
  /// pagar, quando já não há como desfazer de cabeça.
  Future<void> _anotarNaMesa() async {
    final selecionados = _produtos
        .where((p) => (_quantidades[p.id] ?? 0) > 0)
        .toList();
    if (selecionados.isEmpty) return;

    final idMesa = widget.mesa?.id ?? await _escolherMesa();
    if (idMesa == null || !mounted) return;

    final agora = DateTime.now();
    final itens = selecionados
        .map((p) => ConsumoItem(
              idProduto: p.id,
              nome: p.nome,
              precoUnitario: p.preco,
              quantidade: (_quantidades[p.id] ?? 0).toDouble(),
              criadoEm: agora,
            ))
        .toList();

    await _mesaRepo.adicionarItens(idMesa, itens);
    if (!mounted) return;

    _limparConta();

    // Vindo de dentro da mesa, o lugar de ver o resultado é a mesa: voltar é
    // mais útil que uma mensagem. Vindo do menu, a mesa pode ser nova, então
    // a tela dela abre para o usuário ver onde o consumo foi parar.
    if (widget.mesa != null) {
      Navigator.of(context).pop(true);
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MesaPage(idMesa: idMesa)),
    );
  }

  /// Em qual mesa anotar. Devolve nulo se o usuário desistir.
  Future<int?> _escolherMesa() async {
    final abertas = await _mesaRepo.abertas();
    if (!mounted) return null;

    // Nenhuma mesa aberta: abrir uma é o único caminho, e perguntar antes
    // seria uma pergunta de resposta única.
    if (abertas.isEmpty) return _abrirMesaNova();

    return showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Anotar em qual mesa?'),
        children: [
          for (final m in abertas)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(m.mesa.id),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(m.mesa.nome),
                subtitle: Text(
                  '${_moeda.format(m.conta.total)} · '
                  '${contar(m.quantosItens, 'item', 'itens')}',
                ),
              ),
            ),
          const Divider(),
          SimpleDialogOption(
            onPressed: () async {
              final id = await _abrirMesaNova();
              if (ctx.mounted) Navigator.of(ctx).pop(id);
            },
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.add),
              title: Text('Abrir uma mesa nova'),
            ),
          ),
        ],
      ),
    );
  }

  /// Abre uma mesa com nome sugerido e devolve o id.
  ///
  /// Sem formulário de propósito: o nome útil sai do lugar ou dos itens, que
  /// a tela já sabe, e renomear está a um toque dentro da mesa. Pedir para
  /// digitar antes de anotar a primeira cerveja é atrito no lugar errado.
  Future<int> _abrirMesaNova() async {
    final agora = DateTime.now();
    final selecionados = _produtos
        .where((p) => (_quantidades[p.id] ?? 0) > 0)
        .toList();
    final nome = widget.local?.nome ?? _descricaoSugerida(selecionados);

    return _mesaRepo.salvar(
      Mesa(
        nome: nome,
        idEstabelecimento: widget.local?.id,
        criadoEm: agora,
        atualizadoEm: agora,
      ),
    );
  }

  void _avisar(String mensagem) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(mensagem)));
  }

  // ---------- o cardápio inteiro ----------

  /// A tela está mostrando um recorte fechado do catálogo?
  ///
  /// Só aí "todos" tem sentido: num catálogo inteiro sem filtro, "excluir
  /// todos" seria um botão sem contorno, que ninguém sabe onde começa.
  bool get _temRecorte => widget.local != null || widget.semLocal;

  Future<void> _excluirTodos() async {
    final quantos = _produtos.length;
    if (quantos == 0) return;

    final onde = widget.local?.nome ?? 'sem local';

    final confirmou = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir o cardápio inteiro?'),
        content: Text(
          'Apaga ${contar(quantos, 'produto', 'produtos')} de "$onde". '
          'As contas já lançadas continuam inteiras — elas guardam nome e '
          'preço por conta própria. Isso não se desfaz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Excluir tudo'),
          ),
        ],
      ),
    );

    if (confirmou != true) return;

    final apagados = widget.semLocal
        ? await _repo.deletarSemLocal()
        : await _repo.deletarDoEstabelecimento(widget.local!.id!);

    if (!mounted) return;
    _limparConta();
    await _carregar();
    if (!mounted) return;

    _avisar('${contar(apagados, 'produto apagado', 'produtos apagados')}.');
  }

  /// Põe num local todos os produtos que estão sem nenhum.
  ///
  /// É a alternativa não destrutiva a excluir tudo: produto solto costuma ser
  /// um cardápio de verdade, importado antes de haver o cadastro do lugar.
  Future<void> _moverTodosParaLocal() async {
    if (_produtos.isEmpty) return;

    final id = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Mover para qual local?'),
        children: [
          for (final l in _locais)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, l.id),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.storefront_outlined),
                title: Text(l.nome),
              ),
            ),
          if (_locais.isNotEmpty) const Divider(),
          SimpleDialogOption(
            onPressed: () async {
              final novo = await _criarLocal(ctx);
              if (ctx.mounted) Navigator.pop(ctx, novo);
            },
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.add_business_outlined),
              title: Text('Criar um local novo'),
            ),
          ),
        ],
      ),
    );

    if (id == null || !mounted) return;

    final movidos = await _repo.moverSemLocalPara(id);
    if (!mounted) return;

    await _carregar();
    if (!mounted) return;

    _avisar('${contar(movidos, 'produto movido', 'produtos movidos')}.');
    Navigator.of(context).pop();
  }

  /// Pede o nome e cria um local. Devolve o id, ou nulo se desistir.
  Future<int?> _criarLocal(BuildContext ctx) async {
    final ctrl = TextEditingController();

    final confirmou = await showDialog<bool>(
      context: ctx,
      builder: (d) => AlertDialog(
        title: const Text('Nome do local'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Criar'),
          ),
        ],
      ),
    );

    final nome = ctrl.text.trim();
    ctrl.dispose();
    if (confirmou != true || nome.isEmpty) return null;

    return _locaisRepo.garantir(nome);
  }

  // ---------- edição de produto ----------

  Future<void> _editarProduto(Produto produto) async {
    final nomeCtrl = TextEditingController(text: produto.nome);
    final precoCtrl = TextEditingController(
      text: _moeda.format(produto.preco),
    );
    var idLocal = produto.idEstabelecimento;

    final acao = await showModalBottomSheet<String>(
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
              TextField(
                controller: nomeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Item',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: precoCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [CurrencyInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Preço',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              StatefulBuilder(
                builder: (_, setLocal) => DropdownButtonFormField<int?>(
                  initialValue: idLocal,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Local',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Sem local'),
                    ),
                    for (final local in _locais)
                      DropdownMenuItem<int?>(
                        value: local.id,
                        child: Text(local.nome),
                      ),
                  ],
                  onChanged: (id) => setLocal(() => idLocal = id),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(ctx, 'excluir'),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Excluir'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, 'salvar'),
                      child: const Text('Salvar'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );

    final nome = nomeCtrl.text.trim();
    final preco = CurrencyInputFormatter.parse(precoCtrl.text);

    // Lê os campos e libera antes dos awaits: sair pelo caminho de exclusão
    // deixava os controllers pendurados a cada edição.
    nomeCtrl.dispose();
    precoCtrl.dispose();

    if (acao == 'excluir' && produto.id != null) {
      await _repo.deletar(produto.id!);
      _quantidades.remove(produto.id);
      await _recarregarLista();
      return;
    }

    if (acao == 'salvar') {
      await _repo.salvar(produto.copyWith(
        nome: nome.isEmpty ? produto.nome : nome,
        preco: preco,
        idEstabelecimento: idLocal,
        atualizadoEm: DateTime.now(),
      ));
      await _recarregarLista();
    }
  }

  Future<void> _abrirCaptura() async {
    final salvou = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) => CardapioCapturaPage(local: widget.local),
      ),
    );
    if (salvou == true) await _carregar();
  }

  // ---------- tela ----------

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.local?.nome ??
              (widget.semLocal ? 'Produtos sem local' : 'Produtos do cardápio'),
        ),
        actions: [
          IconButton(
            tooltip: 'Contas lançadas',
            onPressed: () => Navigator.pushNamed(
              context,
              ContasConsumidasPage.routeName,
            ),
            icon: const Icon(Icons.receipt_long_outlined),
          ),
          if (_temRecorte && _produtos.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'Agir sobre o cardápio inteiro',
              onSelected: (opcao) {
                if (opcao == 'mover') _moverTodosParaLocal();
                if (opcao == 'excluir') _excluirTodos();
              },
              itemBuilder: (_) => [
                if (widget.semLocal)
                  const PopupMenuItem(
                    value: 'mover',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.drive_file_move_outline),
                      title: Text('Mover todos para um local'),
                    ),
                  ),
                const PopupMenuItem(
                  value: 'excluir',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.delete_sweep_outlined),
                    title: Text('Excluir todos'),
                  ),
                ),
              ],
            ),
        ],
      ),
      // Sem gaveta quando a tela foi empilhada — cardápio de um local, ou
      // "adicionar do cardápio" dentro de uma mesa: o lugar do botão ali é a
      // seta de voltar.
      drawer: widget.local != null || widget.mesa != null || widget.semLocal
          ? null
          : const AppDrawer(currentRoute: ProdutosPage.routeName),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _abrirCaptura,
        icon: const Icon(Icons.photo_camera_outlined),
        label: const Text('Ler cardápio'),
      ),
      bottomNavigationBar: _unidadesNaConta == 0 ? null : _barraDaConta(cs),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _campoBusca(),
                Expanded(
                  child: _produtos.isEmpty ? _vazio(cs) : _lista(cs),
                ),
              ],
            ),
    );
  }

  Widget _campoBusca() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: TextField(
        controller: _buscaCtrl,
        onChanged: (_) => _recarregarLista(),
        decoration: InputDecoration(
          hintText: 'Buscar item',
          isDense: true,
          prefixIcon: const Icon(Icons.search),
          border: const OutlineInputBorder(),
          suffixIcon: _buscaCtrl.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _buscaCtrl.clear();
                    _recarregarLista();
                  },
                ),
        ),
      ),
    );
  }

  Widget _vazio(ColorScheme cs) {
    final tt = Theme.of(context).textTheme;
    final buscando = _buscaCtrl.text.trim().isNotEmpty;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.restaurant_menu, size: 64, color: cs.primary),
            const SizedBox(height: 16),
            Text(
              buscando
                  ? 'Nenhum item com esse nome'
                  : 'Seu catálogo está vazio',
              style: tt.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              buscando
                  ? 'Tente outra palavra.'
                  : 'Fotografe um cardápio para o app ler os itens e os '
                      'preços. Depois é só marcar o que consumiu.',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// Lista com um cabeçalho por lugar.
  ///
  /// Agrupar importa porque o preço só faz sentido junto do cardápio de onde
  /// veio: a mesma `Coca lata` custa diferente no bar e na pizzaria.
  Widget _lista(ColorScheme cs) {
    final linhas = <Widget>[];
    String? lugarAtual;
    var primeiro = true;

    for (final produto in _produtos) {
      final lugar = (produto.nomeEstabelecimento?.trim().isEmpty ?? true)
          ? 'Sem local'
          : produto.nomeEstabelecimento!.trim();

      if (lugar != lugarAtual) {
        lugarAtual = lugar;
        linhas.add(Padding(
          padding: EdgeInsets.fromLTRB(16, primeiro ? 8 : 20, 16, 4),
          child: Text(
            lugar,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ));
        primeiro = false;
      }

      linhas.add(_linhaProduto(produto, cs));
    }

    return ListView(
      padding: listViewPaddingWithBottomInset(
        context,
        const EdgeInsets.only(bottom: 8),
      ),
      children: linhas,
    );
  }

  Widget _linhaProduto(Produto produto, ColorScheme cs) {
    final qtd = _quantidades[produto.id] ?? 0;
    final selecionado = qtd > 0;

    return ListTile(
      dense: true,
      selected: selecionado,
      selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.4),
      onTap: () => _mudarQuantidade(produto, 1),
      onLongPress: () => _editarProduto(produto),
      title: Text(produto.nome),
      subtitle: Text(_moeda.format(produto.preco)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Tirar uma unidade',
            visualDensity: VisualDensity.compact,
            onPressed:
                selecionado ? () => _mudarQuantidade(produto, -1) : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          SizedBox(
            width: 24,
            child: Text(
              '$qtd',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: selecionado ? cs.primary : cs.onSurfaceVariant,
                  ),
            ),
          ),
          IconButton(
            tooltip: 'Somar uma unidade',
            visualDensity: VisualDensity.compact,
            onPressed: () => _mudarQuantidade(produto, 1),
            icon: const Icon(Icons.add_circle_outline),
          ),
          // Alterar e excluir só existiam no toque longo, que ninguém
          // descobre. O botão é o que torna a ação existente de verdade.
          IconButton(
            tooltip: 'Alterar ou excluir',
            visualDensity: VisualDensity.compact,
            onPressed: () => _editarProduto(produto),
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _barraDaConta(ColorScheme cs) {
    return SafeArea(
      child: Material(
        color: cs.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Limpar a conta',
                onPressed: _limparConta,
                icon: const Icon(Icons.remove_shopping_cart_outlined),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _moeda.format(_totalDaConta),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      contar(_unidadesNaConta, 'unidade', 'unidades'),
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _anotarNaMesa,
                icon: const Icon(Icons.table_restaurant_outlined),
                label: Text(
                  widget.mesa == null ? 'Anotar na mesa' : 'Adicionar',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
