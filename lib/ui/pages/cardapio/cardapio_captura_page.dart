import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';
import 'package:vox_finance/ui/core/service/cardapio/comparacao_cardapio.dart';
import 'package:vox_finance/ui/core/service/cardapio/reconhecedor_cardapio.dart';
import 'package:vox_finance/ui/core/utils/currency_input_formatter.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';
import 'package:vox_finance/ui/data/models/estabelecimento.dart';
import 'package:vox_finance/ui/data/modules/produtos/estabelecimento_repository.dart';
import 'package:vox_finance/ui/data/modules/produtos/produto_repository.dart';
import 'package:vox_finance/ui/pages/cardapio/cardapio_marcacao_page.dart';
import 'package:vox_finance/ui/pages/cardapio/widgets/folha_diferencas_cardapio.dart';
import 'package:vox_finance/ui/pages/home/home_ocr.dart'
    show escolherFonteImagem, FonteImagem;

/// Lê a foto de um cardápio e deixa o usuário corrigir antes de salvar.
///
/// A tela de revisão não é enfeite: o OCR erra preço, cola duas colunas e
/// perde acento, e salvar direto no catálogo encheria a base de produto
/// errado que ninguém mais conferiria depois.
class CardapioCapturaPage extends StatefulWidget {
  /// O local a que este cardápio pertence.
  ///
  /// Vem preenchido quando a tela foi aberta de dentro de um local; nulo
  /// quando o usuário entrou direto e ainda vai escolher.
  final Estabelecimento? local;

  const CardapioCapturaPage({super.key, this.local});

  static const routeName = '/cardapio';

  @override
  State<CardapioCapturaPage> createState() => _CardapioCapturaPageState();
}

class _CardapioCapturaPageState extends State<CardapioCapturaPage> {
  final _picker = ImagePicker();
  final _repo = ProdutoRepository();
  final _locaisRepo = EstabelecimentoRepository();
  final _reconhecedor = const ReconhecedorCardapioLocal();

  final List<_ItemEditavel> _itens = [];
  List<Estabelecimento> _locais = const [];

  Estabelecimento? _local;
  String _textoLido = '';
  bool _lendo = false;
  bool _salvando = false;
  bool _leuAlgumaImagem = false;

  @override
  void initState() {
    super.initState();
    _local = widget.local;
    _carregarLocais();
  }

  @override
  void dispose() {
    for (final item in _itens) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> _carregarLocais() async {
    final locais = await _locaisRepo.listar();
    if (!mounted) return;
    setState(() => _locais = locais);
  }

  void _avisar(String mensagem) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(mensagem)));
  }

  // ---------- leitura ----------

  Future<void> _lerCardapio() async {
    // O plugin de OCR não tem implementação web. Sem este aviso, a web
    // mostraria um erro de plugin ausente, que não diz nada a quem usa.
    if (kIsWeb) {
      _avisar('Ler cardápio por foto funciona no aplicativo do celular. '
          'Os produtos lidos lá aparecem aqui pelo sincronismo.');
      return;
    }

    final fonte = await escolherFonteImagem(context);
    if (fonte == null) return;

    final imagem = await _picker.pickImage(
      source: fonte == FonteImagem.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      // Sem `maxWidth`/`maxHeight` de propósito: com eles o image_picker
      // reduz e **reencoda** a foto antes do OCR, e num cardápio de página
      // inteira é justamente a letra do preço que não sobrevive a isso. Foi
      // o que fez uma foto boa não ser lida. O custo é um arquivo maior, que
      // o ML Kit aguenta; a memória fica no nativo, não no Dart.
    );
    if (imagem == null) return;

    setState(() => _lendo = true);

    LeituraCardapio? leitura;
    try {
      leitura = await _reconhecedor.reconhecer(imagem.path);
    } on ReconhecimentoCardapioException catch (e) {
      _avisar(e.toString());
    } finally {
      if (mounted) setState(() => _lendo = false);
    }

    if (leitura == null || !mounted) return;

    setState(() {
      _leuAlgumaImagem = true;
      _textoLido = leitura!.textoBruto;
    });

    if (leitura.vazia) {
      _avisar('Nenhum item com preço foi reconhecido nesta foto.');
    }

    // Abre a conferência mesmo sem item nenhum: ver a foto sem marcação
    // nenhuma já diz muito mais que uma mensagem de erro, e de lá dá para
    // abrir o texto lido pelo OCR.
    //
    // Conferência na própria foto antes de virar lista: é lá que dá para ver
    // o que o OCR deixou passar, olhando o pedaço do cardápio sem marcação.
    final escolhidos = await Navigator.push<List<ItemCardapio>>(
      context,
      MaterialPageRoute(
        builder: (_) => CardapioMarcacaoPage(leitura: leitura!),
      ),
    );

    if (escolhidos == null || !mounted) return;

    setState(() {
      // Acrescenta em vez de substituir: cardápio de restaurante costuma
      // ter várias páginas, e o usuário fotografa uma de cada vez.
      _itens.addAll(escolhidos.map(_ItemEditavel.doItem));
    });
  }

  /// Mostra o texto cru que o OCR enxergou.
  ///
  /// É o que separa "a foto saiu ruim" de "a foto está boa, o pareamento que
  /// falhou". Sem ver isso, uma lista vazia não diz o que corrigir.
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
                const SizedBox(height: 4),
                Text(
                  'Se o texto aqui está certo mas a lista saiu curta, '
                  'acrescente os itens que faltaram na mão.',
                  style: tt.bodySmall,
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: SingleChildScrollView(
                    controller: scroll,
                    child: SelectableText(
                      _textoLido.trim().isEmpty
                          ? 'O OCR não enxergou texto nenhum nesta foto. '
                              'Tente mais luz, menos ângulo e enquadrando só '
                              'a parte do cardápio com os preços.'
                          : _textoLido,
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

  // ---------- edição da lista ----------

  void _adicionarItemVazio() {
    setState(() => _itens.add(_ItemEditavel.vazio()));
  }

  void _removerItem(int indice) {
    setState(() => _itens.removeAt(indice).dispose());
  }

  /// Os itens válidos da lista, como vão para o catálogo.
  List<ItemCardapio> _itensProntos() {
    final prontos = <ItemCardapio>[];
    for (final item in _itens) {
      final nome = item.nomeCtrl.text.trim();
      final preco = CurrencyInputFormatter.parse(item.precoCtrl.text);
      if (nome.isEmpty || preco <= 0) continue;
      prontos.add(ItemCardapio(nome: nome, preco: preco));
    }
    return prontos;
  }

  // ---------- salvar ----------

  Future<void> _salvar() async {
    final prontos = _itensProntos();

    if (prontos.isEmpty) {
      _avisar('Informe pelo menos um item com nome e preço.');
      return;
    }

    final comparacao = compararComCatalogo(
      prontos,
      await _repo.precosAtuais(idEstabelecimento: _local?.id),
    );
    if (!mounted) return;

    final aprovados = await showModalBottomSheet<List<ItemCardapio>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FolhaDiferencasCardapio(
        comparacao: comparacao,
        nomeLocal: _local?.nome,
      ),
    );

    if (aprovados == null || aprovados.isEmpty || !mounted) return;

    setState(() => _salvando = true);

    final resultado = await _repo.importarDoCardapio(
      aprovados,
      idEstabelecimento: _local?.id,
    );

    if (!mounted) return;
    setState(() => _salvando = false);

    _avisar(
      'Catálogo atualizado: '
      '${contar(resultado.novos, 'produto novo', 'produtos novos')}'
      '${resultado.atualizados > 0 ? ' e ${contar(resultado.atualizados, 'preço atualizado', 'preços atualizados')}' : ''}.',
    );

    Navigator.pop(context, true);
  }

  // ---------- tela ----------

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final temItens = _itens.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _local == null ? 'Ler cardápio' : 'Cardápio: ${_local!.nome}',
        ),
        actions: [
          if (_leuAlgumaImagem)
            IconButton(
              tooltip: 'Ver o texto lido pelo OCR',
              onPressed: _verTextoLido,
              icon: const Icon(Icons.text_snippet_outlined),
            ),
          if (temItens)
            IconButton(
              tooltip: 'Adicionar item que o OCR não pegou',
              onPressed: _salvando ? null : _adicionarItemVazio,
              icon: const Icon(Icons.add),
            ),
        ],
      ),
      body: _lendo
          ? const Center(child: CircularProgressIndicator())
          : temItens
              ? _listaDeRevisao()
              : _convite(cs),
      bottomNavigationBar: temItens ? _barraSalvar(cs) : null,
    );
  }

  /// Primeira tela: o convite para fotografar.
  Widget _convite(ColorScheme cs) {
    final tt = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.menu_book_outlined, size: 72, color: cs.primary),
            const SizedBox(height: 16),
            Text(
              _leuAlgumaImagem
                  ? 'Nenhum item ficou na lista'
                  : 'Fotografe o cardápio',
              style: tt.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              _leuAlgumaImagem
                  ? 'Veja o texto lido para saber se o problema foi a foto, '
                      'e acrescente os itens na mão se precisar.'
                  : 'Os itens e preços reconhecidos aparecem aqui para você '
                      'conferir antes de entrar no catálogo.',
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _lerCardapio,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(
                _leuAlgumaImagem
                    ? 'Tentar outra foto'
                    : 'Tirar foto ou escolher imagem',
              ),
            ),
            const SizedBox(height: 8),
            if (_leuAlgumaImagem)
              TextButton.icon(
                onPressed: _verTextoLido,
                icon: const Icon(Icons.text_snippet_outlined),
                label: const Text('Ver o texto lido'),
              ),
            TextButton.icon(
              onPressed: _adicionarItemVazio,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Digitar os itens na mão'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _listaDeRevisao() {
    final cs = Theme.of(context).colorScheme;

    return ListView.separated(
      padding: listViewPaddingWithBottomInset(
        context,
        const EdgeInsets.fromLTRB(12, 12, 12, 12),
      ),
      itemCount: _itens.length + 2,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        if (i == 0) return _seletorDeLocal(cs);
        if (i == _itens.length + 1) {
          return Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _lerCardapio,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Ler outra página do cardápio'),
            ),
          );
        }
        return _linhaItem(i - 1, cs);
      },
    );
  }

  /// Onde este cardápio vai parar.
  ///
  /// Quando a tela foi aberta de dentro de um local, o destino é fixo e só
  /// aparece escrito: trocá-lo aqui seria sair do lugar em que o usuário
  /// estava, sem dizer.
  Widget _seletorDeLocal(ColorScheme cs) {
    if (widget.local != null) {
      return Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: Icon(Icons.storefront_outlined, color: cs.primary),
          title: Text(widget.local!.nome),
          subtitle: const Text('Os itens entram no cardápio deste local'),
        ),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: DropdownButtonFormField<int?>(
          initialValue: _local?.id,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Local deste cardápio',
            prefixIcon: Icon(Icons.storefront_outlined),
            border: InputBorder.none,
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
          onChanged: (id) {
            setState(() {
              _local = id == null
                  ? null
                  : _locais.firstWhere((l) => l.id == id);
            });
          },
        ),
      ),
    );
  }

  Widget _linhaItem(int indice, ColorScheme cs) {
    final item = _itens[indice];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: item.nomeCtrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Item',
                  isDense: true,
                  border: UnderlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: TextField(
                controller: item.precoCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [CurrencyInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Preço',
                  isDense: true,
                  border: UnderlineInputBorder(),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Remover da lista',
              onPressed: () => _removerItem(indice),
              icon: Icon(Icons.close, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _barraSalvar(ColorScheme cs) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                contar(_itens.length, 'item na lista', 'itens na lista'),
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            FilledButton.icon(
              onPressed: _salvando ? null : _salvar,
              icon: const Icon(Icons.save_outlined),
              label: Text(_salvando ? 'Salvando...' : 'Revisar e salvar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Uma linha editável da revisão.
class _ItemEditavel {
  final TextEditingController nomeCtrl;
  final TextEditingController precoCtrl;

  _ItemEditavel({required this.nomeCtrl, required this.precoCtrl});

  factory _ItemEditavel.doItem(ItemCardapio item) {
    return _ItemEditavel(
      nomeCtrl: TextEditingController(text: item.nome),
      // Passa pelo formatador para o campo nascer como `R$ 45,00`, igual ao
      // que o usuário vê ao digitar.
      precoCtrl: TextEditingController(text: _formatarCentavos(item.preco)),
    );
  }

  factory _ItemEditavel.vazio() {
    return _ItemEditavel(
      nomeCtrl: TextEditingController(),
      precoCtrl: TextEditingController(),
    );
  }

  void dispose() {
    nomeCtrl.dispose();
    precoCtrl.dispose();
  }
}

/// Texto inicial do campo de preço, no formato que o formatador produz.
String _formatarCentavos(double valor) {
  final centavos = (valor * 100).round().toString();
  return CurrencyInputFormatter()
      .formatEditUpdate(
        const TextEditingValue(),
        TextEditingValue(text: centavos),
      )
      .text;
}
