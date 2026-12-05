import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vox_finance/sync/sync.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:intl/intl.dart';
import 'package:vox_finance/ui/data/models/lembrete.dart';
import 'package:vox_finance/ui/data/modules/lembretes/lembrete_repository.dart';
import 'package:vox_finance/ui/widgets/app_drawer.dart';
import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/layout/rolagem_esconde_fab.dart';
import 'package:vox_finance/ui/widgets/vox_empty_state.dart';
import 'package:vox_finance/ui/core/theme/app_theme.dart';

class LembretesPage extends StatefulWidget {
  const LembretesPage({super.key});

  @override
  State<LembretesPage> createState() => _LembretesPageState();
}

class _LembretesPageState extends State<LembretesPage> {
  final _repo = LembreteRepository();
  final _fmt = DateFormat('dd/MM/yyyy HH:mm');

  bool _loading = true;
  List<Lembrete> _items = const [];
  bool _mostrarConcluidos = false;

  @override
  void initState() {
    super.initState();
    Sync.ouvir(_quandoSync);
    _load();
  }

  @override
  void dispose() {
    Sync.esquecer(_quandoSync);
    super.dispose();
  }

  void _quandoSync(ResultadoSync r) {
    if (!mounted || r.baixou <= 0) return;
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final rows = await _repo.listar(incluirConcluidos: _mostrarConcluidos);
    if (!mounted) return;
    setState(() {
      _items = rows;
      _loading = false;
    });
  }

  Future<DateTime?> _pickDateTime(
    BuildContext context, {
    DateTime? initial,
  }) async {
    final now = DateTime.now();
    final base = initial ?? now.add(const Duration(hours: 1));
    final d = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 5),
    );
    if (d == null) return null;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (t == null) return null;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  Future<void> _openForm({Lembrete? item}) async {
    final tituloCtrl = TextEditingController(text: item?.titulo ?? '');
    final descCtrl = TextEditingController(text: item?.descricao ?? '');
    DateTime dataHora = item?.dataHora ?? DateTime.now().add(const Duration(hours: 1));

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModal) {
            final mq = MediaQuery.of(ctx);
            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  28 + mq.viewInsets.bottom + mq.viewPadding.bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: tituloCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Título',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: descCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Descrição (opcional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Data e hora'),
                      subtitle: Text(_fmt.format(dataHora)),
                      trailing: const Icon(Icons.calendar_today),
                      onTap: () async {
                        final picked = await _pickDateTime(ctx, initial: dataHora);
                        if (picked == null) return;
                        setModal(() => dataHora = picked);
                      },
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () async {
                          final titulo = tituloCtrl.text.trim();
                          if (titulo.isEmpty) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('Informe o título.')),
                            );
                            return;
                          }
                          await _repo.salvar(
                            Lembrete(
                              id: item?.id,
                              titulo: titulo,
                              descricao: descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
                              dataHora: dataHora,
                              concluido: item?.concluido ?? false,
                              criadoEm: item?.criadoEm ?? DateTime.now(),
                            ),
                          );
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        },
                        child: const Text('Salvar'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (ok == true) {
      await _load();
      unawaited(Sync.agora());
    }
  }

  Future<void> _delete(Lembrete item) async {
    if (item.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir lembrete'),
        content: Text('Deseja excluir "${item.titulo}"?'),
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
    await _repo.deletar(item.id!);
    await _load();
    unawaited(Sync.agora());
  }

  /// Data e descricao em linhas separadas, com respiro entre elas.
  ///
  /// Antes as duas vinham num Text so, unidas por uma quebra de linha: sem
  /// espaco entre elas e com a descricao do mesmo peso da data, o tile virava
  /// um paragrafo cinza onde nada se destacava.
  Widget _subtitulo(BuildContext context, Lembrete it) {
    final cs = Theme.of(context).colorScheme;
    final descricao = it.descricao?.trim() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 4),
        Text(
          _fmt.format(it.dataHora),
          style: TextStyle(
            color: cs.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (descricao.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            descricao,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: cs.onSurfaceVariant.withValues(alpha: 0.85),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return RolagemEscondeFab(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Lembretes'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
            IconButton(
              tooltip: _mostrarConcluidos ? 'Ocultar concluídos' : 'Mostrar concluídos',
              icon: Icon(_mostrarConcluidos ? Icons.check_circle : Icons.check_circle_outline),
              onPressed: () async {
                setState(() => _mostrarConcluidos = !_mostrarConcluidos);
                await _load();
              },
            ),
          ],
        ),
        drawer: const AppDrawer(currentRoute: '/lembretes'),
        floatingActionButton: FabOcultavel(
          child: FloatingActionButton(
            onPressed: () => _openForm(),
            child: const Icon(Icons.add),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _items.isEmpty
                ? VoxEmptyState(
                    icone: Icons.alarm_outlined,
                    titulo: 'Nenhum lembrete',
                    descricao:
                        'Crie um lembrete para não esquecer de pagar, cobrar '
                        'ou renegociar algo numa data.',
                    rotuloAcao: 'Criar lembrete',
                    onAcao: _openForm,
                  )
                // `separated`, e nao `builder`: o `cardTheme` do app zera a
                // margem do Card, entao sem separador os lembretes encostam
                // um no outro e a lista vira um bloco so.
                : ListView.separated(
                    padding: listViewPaddingWithBottomInset(
                      context,
                      const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    ),
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final it = _items[i];
                      final danger = Theme.of(context).colorScheme.error;
                      final theme = Theme.of(context);

                      return Slidable(
                        key: ValueKey(it.id ?? i),
                        startActionPane: ActionPane(
                          motion: const DrawerMotion(),
                          extentRatio: 0.22,
                          children: [
                            CustomSlidableAction(
                              onPressed: (_) async {
                                if (it.id == null) return;
                                await _repo.marcarConcluido(it.id!, !it.concluido);
                                await _load();
                                unawaited(Sync.agora());
                              },
                              backgroundColor: it.concluido
                                  ? VoxCores.of(context).atencao
                                  : Theme.of(context).colorScheme.primary,
                              borderRadius: BorderRadius.circular(12),
                              child: Icon(
                                it.concluido ? Icons.undo : Icons.check_circle,
                                size: 28,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                        endActionPane: ActionPane(
                          motion: const DrawerMotion(),
                          extentRatio: 0.35,
                          children: [
                            CustomSlidableAction(
                              onPressed: (_) => _openForm(item: it),
                              backgroundColor: theme.colorScheme.surface,
                              borderRadius: BorderRadius.circular(12),
                              child: Icon(Icons.edit, size: 28, color: theme.colorScheme.primary),
                            ),
                            CustomSlidableAction(
                              onPressed: (_) => _delete(it),
                              backgroundColor: danger,
                              borderRadius: BorderRadius.circular(12),
                              child: const Icon(Icons.delete, size: 28, color: Colors.white),
                            ),
                          ],
                        ),
                        child: Card(
                          child: ListTile(
                            // A data e a descricao empilhadas enchem o tile;
                            // com o padding padrao o texto encosta na borda.
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            leading: Icon(
                              it.concluido ? Icons.check_circle : Icons.notifications_active_outlined,
                              color: it.concluido ? Theme.of(context).colorScheme.primary : null,
                            ),
                            title: Text(
                              it.titulo,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                decoration: it.concluido ? TextDecoration.lineThrough : null,
                              ),
                            ),
                            subtitle: _subtitulo(context, it),
                            onTap: () => _openForm(item: it),
                          ),
                        ),
                      );
                    },
                  ),
    ),
    );
  }
}

