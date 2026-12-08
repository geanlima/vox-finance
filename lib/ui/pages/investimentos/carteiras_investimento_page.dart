import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:intl/intl.dart';
import 'package:vox_finance/ui/core/utils/currency_input_formatter.dart';
import 'package:vox_finance/ui/data/models/conta_bancaria.dart';
import 'package:vox_finance/ui/data/models/investimento_carteira.dart';
import 'package:vox_finance/ui/data/models/investimento_cdi_config.dart';
import 'package:vox_finance/ui/data/models/investimento_layout_catalog.dart';
import 'package:vox_finance/ui/data/modules/investimentos/carteira_investimento_repository.dart';
import 'package:vox_finance/ui/data/modules/investimentos/cdi/investimento_cdi_config_repository.dart';
import 'package:vox_finance/ui/data/modules/contas_bancarias/conta_bancaria_repository.dart';
import 'package:vox_finance/ui/pages/investimentos/bluminers/bluminers_page.dart';
import 'package:vox_finance/ui/pages/investimentos/cdi/cdi_carteira_page.dart';
import 'package:vox_finance/ui/pages/investimentos/cdi/cdi_movimentacoes_page.dart';
import 'package:vox_finance/ui/widgets/app_drawer.dart';
import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';

/// Lista de carteiras; cada uma usa um layout (ex.: Bluminers).
class CarteirasInvestimentoPage extends StatefulWidget {
  const CarteirasInvestimentoPage({super.key});

  @override
  State<CarteirasInvestimentoPage> createState() =>
      _CarteirasInvestimentoPageState();
}

class _CarteirasInvestimentoPageState extends State<CarteirasInvestimentoPage> {
  final _repo = CarteiraInvestimentoRepository();
  final _cdiCfgRepo = InvestimentoCdiConfigRepository();
  final _contasRepo = ContaBancariaRepository();
  final _fmt = DateFormat('dd/MM/yyyy', 'pt_BR');

  bool _loading = true;
  List<InvestimentoCarteira> _itens = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final rows = await _repo.listar();
    if (!mounted) return;
    setState(() {
      _itens = rows;
      _loading = false;
    });
  }

  Future<void> _abrirCarteira(InvestimentoCarteira c) async {
    if (c.id == null) return;

    switch (c.layout) {
      case 'bluminers':
        await Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder:
                (_) => BluminersPage(
                  idCarteira: c.id!,
                  nomeCarteira: c.nome,
                ),
          ),
        );
        await _load();
        return;
      case 'cdi_faixas':
        await Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder:
                (_) => CdiCarteiraPage(
                  idCarteira: c.id!,
                  nomeCarteira: c.nome,
                ),
          ),
        );
        await _load();
        return;
      default:
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Layout "${InvestimentoLayoutCatalog.tituloOuId(c.layout)}" ainda não está disponível no app.',
            ),
          ),
        );
    }
  }

  Future<void> _abrirMovimentacoes(InvestimentoCarteira c) async {
    if (c.id == null) return;
    if (c.layout != 'cdi_faixas') {
      // Por enquanto, movimentações detalhadas só no layout CDI.
      await _abrirCarteira(c);
      return;
    }

    final cfg = await _cdiCfgRepo.porCarteira(c.id!);
    final saldoInicial = cfg?.saldoBase ?? 0.0;
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CdiMovimentacoesPage(
          idCarteira: c.id!,
          nomeCarteira: c.nome,
          saldoInicial: saldoInicial,
        ),
      ),
    );
  }

  Future<void> _openForm({InvestimentoCarteira? item}) async {
    var layoutId = item?.layout ?? InvestimentoLayoutCatalog.padraoId;
    if (!InvestimentoLayoutCatalog.existe(layoutId)) {
      layoutId = InvestimentoLayoutCatalog.padraoId;
    }

    // As leituras no banco acontecem aqui, antes de a folha existir: um
    // `initState` nao pode esperar por `await`, e preencher o formulario
    // depois de aberto faria os campos piscarem.
    final fmtValor = NumberFormat('#,##0.00', 'pt_BR');
    final fmtTaxa = NumberFormat('0.000000', 'pt_BR');
    final contas = await _contasRepo.getContasBancarias(apenasAtivas: true);

    final _CarteiraFormInicial inicial;
    if (item?.id != null && layoutId == 'cdi_faixas') {
      // Editando uma carteira CDI: os campos nascem do que esta salvo.
      final cfg = await _cdiCfgRepo.porCarteira(item!.id!);
      inicial = _CarteiraFormInicial(
        nome: item.nome,
        layoutId: layoutId,
        limite: fmtValor.format(cfg?.limiteFaixa ?? 10000),
        saldoBase: fmtValor.format(cfg?.saldoBase ?? 0),
        cdiBase: fmtValor.format(cfg?.cdiBaseAnual ?? 0),
        pctAte: fmtValor.format(cfg?.pctAteLimite ?? 0),
        pctAcima: fmtValor.format(cfg?.pctAcimaLimite ?? 0),
        taxaDiaria: fmtTaxa.format(cfg?.taxaDiariaFixa ?? 0.000433),
        aporte: fmtValor.format(cfg?.aporteFixo ?? 2000),
        usarTaxaFixa: cfg?.usarTaxaFixa ?? false,
        considerarFds: cfg?.considerarFimSemana ?? false,
        considerarFeriados: cfg?.considerarFeriados ?? false,
        idConta: cfg?.idContaBancaria,
        contas: contas,
      );
    } else {
      // Carteira nova. Os percentuais nascem em 120/100, e nao em zero como
      // na edicao -- la o zero e um valor salvo, aqui seria um padrao ruim.
      inicial = _CarteiraFormInicial(
        nome: item?.nome ?? '',
        layoutId: layoutId,
        limite: fmtValor.format(10000),
        saldoBase: fmtValor.format(0),
        cdiBase: fmtValor.format(0),
        pctAte: fmtValor.format(120),
        pctAcima: fmtValor.format(100),
        taxaDiaria: fmtTaxa.format(0.000433),
        aporte: fmtValor.format(2000),
        usarTaxaFixa: false,
        considerarFds: false,
        considerarFeriados: false,
        idConta: null,
        contas: contas,
      );
    }

    if (!mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _CarteiraFormSheet(
        item: item,
        inicial: inicial,
        repo: _repo,
        cdiCfgRepo: _cdiCfgRepo,
      ),
    );
    if (ok == true) await _load();
  }

  Future<void> _excluir(InvestimentoCarteira c) async {
    if (c.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Excluir carteira'),
            content: Text(
              'Isso apaga movimentações e configuração desta carteira. Continuar?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Excluir'),
              ),
            ],
          ),
    );
    if (ok != true) return;
    try {
      await _repo.deletar(c.id!);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final danger = Colors.red.shade400;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Carteiras de investimento'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      drawer: const AppDrawer(currentRoute: '/investimentos/carteiras'),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openForm(),
        child: const Icon(Icons.add),
      ),
      body:
          _loading
              ? const Center(child: CircularProgressIndicator())
              : _itens.isEmpty
              ? const Center(child: Text('Nenhuma carteira cadastrada.'))
              : ListView.builder(
                  padding: listViewPaddingWithBottomInset(context, const EdgeInsets.all(12)),
                  itemCount: _itens.length,
                  itemBuilder: (_, i) {
                    final c = _itens[i];
                    final layoutTitulo =
                        InvestimentoLayoutCatalog.tituloOuId(c.layout);
                    return Slidable(
                      key: ValueKey(c.id ?? i),
                      startActionPane: ActionPane(
                        motion: const DrawerMotion(),
                        extentRatio: 0.35,
                        children: [
                          CustomSlidableAction(
                            onPressed: (_) => _abrirMovimentacoes(c),
                            backgroundColor: theme.colorScheme.surface,
                            borderRadius: BorderRadius.circular(12),
                            child: Icon(
                              Icons.receipt_long,
                              size: 28,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                      endActionPane: ActionPane(
                        motion: const DrawerMotion(),
                        extentRatio: 0.35,
                        children: [
                          CustomSlidableAction(
                            onPressed: (_) => _openForm(item: c),
                            backgroundColor: theme.colorScheme.surface,
                            borderRadius: BorderRadius.circular(12),
                            child: Icon(
                              Icons.edit,
                              size: 28,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          CustomSlidableAction(
                            onPressed: (_) {
                              _excluir(c);
                            },
                            backgroundColor: danger,
                            borderRadius: BorderRadius.circular(12),
                            child: Icon(
                              Icons.delete,
                              size: 28,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      child: Card(
                        child: ListTile(
                          leading: const Icon(Icons.account_balance_wallet_outlined),
                          title: Text(c.nome),
                          subtitle: Text(
                            'Layout: $layoutTitulo • ${_fmt.format(c.criadoEm)}',
                          ),
                          trailing: IconButton(
                            tooltip: 'Abrir carteira',
                            icon: const Icon(Icons.chevron_right),
                            onPressed: () => _abrirCarteira(c),
                          ),
                          onTap: () => _openForm(item: c),
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}

/// Os valores com que o formulário de carteira nasce.
///
/// Vem pronto de fora porque montá-lo exige ler o banco, e `initState` não
/// pode esperar por um `await`.
class _CarteiraFormInicial {
  const _CarteiraFormInicial({
    required this.nome,
    required this.layoutId,
    required this.limite,
    required this.saldoBase,
    required this.cdiBase,
    required this.pctAte,
    required this.pctAcima,
    required this.taxaDiaria,
    required this.aporte,
    required this.usarTaxaFixa,
    required this.considerarFds,
    required this.considerarFeriados,
    required this.idConta,
    required this.contas,
  });

  final String nome;
  final String layoutId;
  final String limite;
  final String saldoBase;
  final String cdiBase;
  final String pctAte;
  final String pctAcima;
  final String taxaDiaria;
  final String aporte;
  final bool usarTaxaFixa;
  final bool considerarFds;
  final bool considerarFeriados;
  final int? idConta;
  final List<ContaBancaria> contas;
}

/// O formulário de carteira, dentro do bottom sheet.
///
/// É um widget com estado próprio, e não um `StatefulBuilder` dentro do
/// método que abre a folha, porque os `TextEditingController` precisam viver
/// exatamente enquanto a folha estiver na árvore. Criados no método, eles
/// eram descartados na linha seguinte ao `await showModalBottomSheet` -- que
/// retorna assim que alguém chama `Navigator.pop`, com a folha ainda animando
/// o fechamento. O próximo redesenho de um `TextField` encontrava o
/// controller morto, e o erro escalava para uma falha de framework que
/// derrubava o app. Aqui o `dispose` acontece quando o widget sai da árvore,
/// que é quando a animação termina.
class _CarteiraFormSheet extends StatefulWidget {
  const _CarteiraFormSheet({
    required this.item,
    required this.inicial,
    required this.repo,
    required this.cdiCfgRepo,
  });

  final InvestimentoCarteira? item;
  final _CarteiraFormInicial inicial;
  final CarteiraInvestimentoRepository repo;
  final InvestimentoCdiConfigRepository cdiCfgRepo;

  @override
  State<_CarteiraFormSheet> createState() => _CarteiraFormSheetState();
}

class _CarteiraFormSheetState extends State<_CarteiraFormSheet> {
  late final TextEditingController _nomeCtrl;
  late final TextEditingController _limiteCtrl;
  late final TextEditingController _saldoBaseCtrl;
  late final TextEditingController _cdiBaseCtrl;
  late final TextEditingController _pctAteCtrl;
  late final TextEditingController _pctAcimaCtrl;
  late final TextEditingController _taxaDiariaCtrl;
  late final TextEditingController _aporteCtrl;

  late String _layoutId;
  late bool _usarTaxaFixa;
  late bool _considerarFds;
  late bool _considerarFeriados;
  late int? _idContaSelecionada;

  @override
  void initState() {
    super.initState();
    final i = widget.inicial;
    _nomeCtrl = TextEditingController(text: i.nome);
    _limiteCtrl = TextEditingController(text: i.limite);
    _saldoBaseCtrl = TextEditingController(text: i.saldoBase);
    _cdiBaseCtrl = TextEditingController(text: i.cdiBase);
    _pctAteCtrl = TextEditingController(text: i.pctAte);
    _pctAcimaCtrl = TextEditingController(text: i.pctAcima);
    _taxaDiariaCtrl = TextEditingController(text: i.taxaDiaria);
    _aporteCtrl = TextEditingController(text: i.aporte);

    _layoutId = i.layoutId;
    _usarTaxaFixa = i.usarTaxaFixa;
    _considerarFds = i.considerarFds;
    _considerarFeriados = i.considerarFeriados;
    _idContaSelecionada = i.idConta;
  }

  @override
  void dispose() {
    _nomeCtrl.dispose();
    _limiteCtrl.dispose();
    _saldoBaseCtrl.dispose();
    _cdiBaseCtrl.dispose();
    _pctAteCtrl.dispose();
    _pctAcimaCtrl.dispose();
    _taxaDiariaCtrl.dispose();
    _aporteCtrl.dispose();
    super.dispose();
  }

  double _parseNumberPt(String s) {
    final raw = s.trim();
    if (raw.isEmpty) return 0;
    return double.tryParse(raw.replaceAll('.', '').replaceAll(',', '.')) ?? 0;
  }

  void _avisar(String mensagem) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensagem)),
    );
  }

  Future<void> _salvar() async {
    final item = widget.item;
    final nome = _nomeCtrl.text.trim();
    if (nome.isEmpty) {
      _avisar('Informe o nome.');
      return;
    }
    if (!InvestimentoLayoutCatalog.existe(_layoutId)) {
      _avisar('Selecione um layout válido.');
      return;
    }
    final id = await widget.repo.salvar(
      InvestimentoCarteira(
        id: item?.id,
        nome: nome,
        layout: _layoutId,
        criadoEm: item?.criadoEm ?? DateTime.now(),
      ),
    );

    if (_layoutId == 'cdi_faixas') {
      // Mantido como estava: a carteira já foi gravada acima, então sair aqui
      // deixa uma carteira CDI sem configuração. É um defeito próprio, não o
      // crash que esta mudança corrige, por isso não foi mexido.
      if (_idContaSelecionada == null) {
        _avisar('Selecione a conta bancária.');
        return;
      }

      await widget.cdiCfgRepo.upsert(
        InvestimentoCdiConfig(
          idCarteira: item?.id ?? id,
          limiteFaixa: CurrencyInputFormatter.parse(_limiteCtrl.text),
          cdiBaseAnual: CurrencyInputFormatter.parse(_cdiBaseCtrl.text),
          pctAteLimite: CurrencyInputFormatter.parse(_pctAteCtrl.text),
          pctAcimaLimite: CurrencyInputFormatter.parse(_pctAcimaCtrl.text),
          idContaBancaria: _idContaSelecionada,
          saldoBase: CurrencyInputFormatter.parse(_saldoBaseCtrl.text),
          usarTaxaFixa: _usarTaxaFixa,
          taxaDiariaFixa: _parseNumberPt(_taxaDiariaCtrl.text),
          aporteFixo: CurrencyInputFormatter.parse(_aporteCtrl.text),
          considerarFimSemana: _considerarFds,
          considerarFeriados: _considerarFeriados,
          criadoEm: DateTime.now(),
        ),
      );
    }

    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final def = InvestimentoLayoutCatalog.porId(_layoutId);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        16 + mq.viewInsets.bottom + mq.viewPadding.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.item == null ? 'Nova carteira' : 'Editar carteira',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nomeCtrl,
              decoration: const InputDecoration(
                labelText: 'Nome',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 12),
            DropdownMenu<String>(
              width: MediaQuery.sizeOf(context).width - 32,
              initialSelection: _layoutId,
              label: const Text('Layout'),
              dropdownMenuEntries: InvestimentoLayoutCatalog.todos
                  .map(
                    (e) => DropdownMenuEntry<String>(
                      value: e.id,
                      label: e.titulo,
                    ),
                  )
                  .toList(),
              onSelected: (v) {
                if (v == null) return;
                setState(() => _layoutId = v);
              },
            ),
            const SizedBox(height: 8),
            Text(
              def?.descricao ?? '',
              style: TextStyle(
                fontSize: 12,
                color:
                    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 12),
            if (_layoutId == 'cdi_faixas') ...[
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Modo de cálculo',
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _usarTaxaFixa,
                        onChanged: (v) => setState(() => _usarTaxaFixa = v),
                        title: const Text('Usar taxa fixa (calibrada)'),
                        subtitle: const Text(
                          'Se ligado, usa (saldo + aporte) × taxa diária, e ignora CDI teórico.',
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _taxaDiariaCtrl,
                              enabled: _usarTaxaFixa,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Taxa diária fixa (decimal)',
                                hintText: 'Ex: 0,000433',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _aporteCtrl,
                              enabled: _usarTaxaFixa,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Aporte fixo (R\$)',
                                hintText: 'Ex: 2.000,00',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int?>(
                initialValue: _idContaSelecionada,
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Selecione...'),
                  ),
                  ...widget.inicial.contas.map(
                    (c) => DropdownMenuItem<int?>(
                      value: c.id,
                      child: Text(c.descricao),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _idContaSelecionada = v),
                decoration: const InputDecoration(
                  labelText: 'Conta bancária (onde lançar o rendimento)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _cdiBaseCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'CDI atual anual (%)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _saldoBaseCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Saldo base (principal) (R\$)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _limiteCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Limite da faixa (R\$)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pctAteCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: '% do CDI (até o limite)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _pctAcimaCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: '% do CDI (acima do limite)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _considerarFds,
                onChanged: (v) => setState(() => _considerarFds = v),
                title: const Text('Considerar fim de semana'),
                subtitle:
                    const Text('Se desmarcado, considera só dias úteis.'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _considerarFeriados,
                onChanged: (v) => setState(() => _considerarFeriados = v),
                title: const Text('Considerar feriados'),
                subtitle: const Text('Se desmarcado, desconsidera feriados.'),
              ),
              const SizedBox(height: 10),
            ],
            FilledButton(
              onPressed: _salvar,
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
  }
}
