// ignore_for_file: use_build_context_synchronously, deprecated_member_use

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:vox_finance/ui/core/service/saldo_service.dart';
import 'package:vox_finance/ui/data/service/db_service.dart';
import 'package:vox_finance/ui/data/modules/contas_bancarias/conta_bancaria_repository.dart';

import 'package:vox_finance/ui/widgets/app_drawer.dart';
import 'package:vox_finance/ui/data/models/conta_bancaria.dart';
import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/widgets/vox_empty_state.dart';

class ContasPage extends StatefulWidget {
  const ContasPage({super.key});

  @override
  State<ContasPage> createState() => _ContasPageState();
}

class _ContasPageState extends State<ContasPage> {
  List<ContaBancaria> _contas = [];

  /// Saldo de hoje por conta, calculado a cada carga.
  ///
  /// Nao e campo do cadastro: vem do saldo inicial mais os lancamentos ja
  /// liquidados. Guardado aqui so para a lista nao recalcular por linha.
  Map<int, SaldoDaConta> _saldos = const {};

  final _moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  final ContaBancariaRepository _repository = ContaBancariaRepository();

  @override
  void initState() {
    super.initState();
    _carregarContas();
  }

  Future<void> _carregarContas() async {
    final lista = await _repository.getContasBancarias();
    final db = await DbService.instance.db;
    final saldos = await saldosDasContas(db, somenteAtivas: false);

    if (!mounted) return;
    setState(() {
      _contas = lista;
      _saldos = {for (final s in saldos) s.idConta: s};
    });
  }

  Future<void> _abrirForm({ContaBancaria? existente}) async {
    String tipoSelecionado = existente?.tipo ?? 'corrente';

    final descricaoController = TextEditingController(
      text: existente?.descricao ?? '',
    );
    final bancoController = TextEditingController(text: existente?.banco ?? '');
    final agenciaController = TextEditingController(
      text: existente?.agencia ?? '',
    );
    final numeroController = TextEditingController(
      text: existente?.numero ?? '',
    );
    final saldoController = TextEditingController(
      text:
          existente == null || existente.saldoInicial == 0
              ? ''
              : existente.saldoInicial.toStringAsFixed(2).replaceAll('.', ','),
    );

    bool ativa = existente?.ativa ?? true;

    await showModalBottomSheet(
      showDragHandle: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final mq = MediaQuery.of(context);
            final viewInsets = mq.viewInsets;
            final sysPadding = mq.padding;

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: viewInsets.bottom + sysPadding.bottom,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(16),
                    ),
                  ),
                  child: SizedBox(
                    height: mq.size.height * 0.7, // altura do bottom sheet
                    child: Column(
                      children: [
                        // =================== CONTEÚDO ROLÁVEL ===================
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // "pegador"
                                Row(
                                  children: [
                                    Icon(
                                      existente == null
                                          ? Icons.add
                                          : Icons.edit,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      existente == null
                                          ? 'Nova conta bancária'
                                          : 'Editar conta bancária',
                                      style:
                                          Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),

                                TextField(
                                  controller: descricaoController,
                                  decoration: const InputDecoration(
                                    labelText: 'Descrição',
                                    hintText: 'Ex.: Nubank, Itaú, Caixa...',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                TextField(
                                  controller: bancoController,
                                  decoration: const InputDecoration(
                                    labelText: 'Banco',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                TextField(
                                  controller: agenciaController,
                                  decoration: const InputDecoration(
                                    labelText: 'Agência',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                TextField(
                                  controller: numeroController,
                                  decoration: const InputDecoration(
                                    labelText: 'Número da conta',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                TextField(
                                  controller: saldoController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'Saldo inicial',
                                    helperText:
                                        'Quanto havia na conta quando você '
                                        'começou a usar o aplicativo',
                                    border: OutlineInputBorder(),
                                    prefixText: 'R\$ ',
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // Tipo da conta (Corrente / Poupança / Investimento)
                                DropdownButtonFormField<String>(
                                  value: tipoSelecionado,
                                  decoration: const InputDecoration(
                                    labelText: 'Tipo da conta',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'corrente',
                                      child: Text('Conta Corrente'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'poupanca',
                                      child: Text('Conta Poupança'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'investimento',
                                      child: Text('Conta de Investimento'),
                                    ),
                                  ],
                                  onChanged: (valor) {
                                    if (valor == null) return;
                                    setModalState(() {
                                      tipoSelecionado = valor;
                                    });
                                  },
                                ),

                                const SizedBox(height: 12),

                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Conta ativa'),
                                  value: ativa,
                                  onChanged: (v) {
                                    setModalState(() {
                                      ativa = v;
                                    });
                                  },
                                ),

                                const SizedBox(height: 8),
                              ],
                            ),
                          ),
                        ),

                        // =================== RODAPÉ FIXO ===================
                        const Divider(height: 1),
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            16,
                            8,
                            16,
                            8 + sysPadding.bottom,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Cancelar'),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton(
                                onPressed: () async {
                                  final desc = descricaoController.text.trim();
                                  if (desc.isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Informe uma descrição para a conta.',
                                        ),
                                      ),
                                    );
                                    return;
                                  }

                                  final conta =
                                      existente ??
                                      ContaBancaria(descricao: desc);

                                  conta
                                    ..descricao = desc
                                    ..banco =
                                        bancoController.text.trim().isEmpty
                                            ? null
                                            : bancoController.text.trim()
                                    ..agencia =
                                        agenciaController.text.trim().isEmpty
                                            ? null
                                            : agenciaController.text.trim()
                                    ..numero =
                                        numeroController.text.trim().isEmpty
                                            ? null
                                            : numeroController.text.trim()
                                    ..tipo = tipoSelecionado
                                    ..ativa = ativa
                                    // Campo vazio vale zero: quem nao sabe o
                                    // saldo de partida nao deve ser impedido
                                    // de cadastrar a conta por causa disso.
                                    ..saldoInicial =
                                        double.tryParse(
                                          saldoController.text
                                              .trim()
                                              .replaceAll('.', '')
                                              .replaceAll(',', '.'),
                                        ) ??
                                        0;

                                  await _repository.salvarContaBancaria(conta);
                                  await _carregarContas();
                                  if (context.mounted) {
                                    Navigator.pop(context);
                                  }
                                },
                                child: Text(
                                  existente == null
                                      ? 'Salvar'
                                      : 'Salvar alterações',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _confirmarExcluir(ContaBancaria conta) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Excluir conta'),
          content: Text(
            'Deseja excluir a conta "${conta.descricao}"?\n'
            '⚠ Isso não apaga os lançamentos antigos, apenas a conta.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Excluir'),
            ),
          ],
        );
      },
    );

    if (confirmar == true && conta.id != null) {
      await _repository.deletarContaBancaria(conta.id!);
      await _carregarContas();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Contas bancárias'), actions: const []),
      drawer: const AppDrawer(currentRoute: '/contas'),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _abrirForm(),
        child: const Icon(Icons.add),
      ),
      body:
          _contas.isEmpty
              ? VoxEmptyState(
                icone: Icons.account_balance_outlined,
                titulo: 'Nenhuma conta bancária',
                descricao:
                    'Cadastre suas contas para dizer de onde sai cada '
                    'pagamento e acompanhar o saldo de cada uma.',
                rotuloAcao: 'Cadastrar conta',
                onAcao: _abrirForm,
              )
              : ListView.separated(
                padding: listViewPaddingWithBottomInset(
                  context,
                  const EdgeInsets.all(16),
                ),
                itemCount: _contas.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final c = _contas[index];

                  return Card(
                    child: ListTile(
                      leading: Icon(
                        Icons.account_balance,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      title: Text(c.descricao),
                      isThreeLine: true,
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              if (c.banco != null && c.banco!.isNotEmpty)
                                c.banco!,
                              if (c.agencia != null && c.agencia!.isNotEmpty)
                                'Ag. ${c.agencia}',
                              if (c.numero != null && c.numero!.isNotEmpty)
                                'Conta ${c.numero}',
                              if (c.tipo != null && c.tipo!.isNotEmpty) c.tipo!,
                            ].join(' • '),
                          ),
                          // O saldo em destaque, porque e a razao de a tela
                          // existir: ela sempre prometeu, no texto do estado
                          // vazio, acompanhar o saldo de cada conta.
                          Builder(
                            builder: (context) {
                              final saldo = _saldos[c.id];
                              if (saldo == null) return const SizedBox.shrink();
                              final cs = Theme.of(context).colorScheme;
                              final negativo = saldo.saldo < 0;
                              return Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  saldo.semMovimento
                                      ? '${_moeda.format(saldo.saldo)} · sem movimento ainda'
                                      : _moeda.format(saldo.saldo),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: negativo ? cs.error : null,
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!c.ativa)
                            const Padding(
                              padding: EdgeInsets.only(right: 8.0),
                              child: Icon(Icons.pause_circle, size: 18),
                            ),
                          IconButton(
                            icon: const Icon(Icons.edit),
                            onPressed: () => _abrirForm(existente: c),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete),
                            onPressed: () => _confirmarExcluir(c),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
    );
  }
}
