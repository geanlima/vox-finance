import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/service/limpar_historico_service.dart';
import 'package:vox_finance/ui/data/service/db_service.dart';
import 'package:vox_finance/ui/widgets/app_drawer.dart';

/// Apaga o historico financeiro anterior a uma data, no banco do aplicativo.
///
/// Substitui a tela que vinha da V2. Aquela operava sobre `vox_finance_v2.db`
/// enquanto o aplicativo real guarda tudo em `vox_finance.db`: o usuario
/// confirmava uma acao irreversivel e o historico dele continuava intacto.
///
/// A confirmacao e uma palavra digitada, e nao uma senha. A senha anterior era
/// uma constante no codigo, entao quem tinha o aplicativo tinha a senha --
/// protegia de engano, nao de pessoa, e dava a impressao errada de ser
/// seguranca. Digitar APAGAR protege exatamente do que da para proteger aqui:
/// do toque sem querer.
class LimparHistoricoPage extends StatefulWidget {
  static const String routeName = '/limpar-historico';

  const LimparHistoricoPage({super.key});

  @override
  State<LimparHistoricoPage> createState() => _LimparHistoricoPageState();
}

class _LimparHistoricoPageState extends State<LimparHistoricoPage> {
  static const String _palavraConfirmacao = 'APAGAR';

  final _data = DateFormat('dd/MM/yyyy');
  final _confirmacao = TextEditingController();

  DateTime _corte = DateTime.now();
  bool _manterVigentes = true;
  bool _rodando = false;
  ResultadoLimpeza? _resultado;
  String? _erro;

  bool get _liberado =>
      _confirmacao.text.trim().toUpperCase() == _palavraConfirmacao;

  @override
  void dispose() {
    _confirmacao.dispose();
    super.dispose();
  }

  Future<void> _escolherData() async {
    final escolhida = await showDatePicker(
      context: context,
      initialDate: _corte,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      helpText: 'Apagar o que for anterior a',
    );
    if (escolhida != null) setState(() => _corte = escolhida);
  }

  Future<void> _limpar() async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Apagar o histórico?'),
            content: Text(
              'Tudo que for anterior a ${_data.format(_corte)} será apagado deste '
              'aparelho e também do servidor na próxima sincronização.\n\n'
              '${_manterVigentes ? 'O que ainda está em aberto será mantido.' : 'Inclusive o que ainda está em aberto.'}\n\n'
              'Esta ação não pode ser desfeita.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Apagar'),
              ),
            ],
          ),
    );
    if (confirmado != true) return;

    setState(() {
      _rodando = true;
      _erro = null;
      _resultado = null;
    });

    try {
      final db = await DbService.instance.db;

      // Transacao unica: a limpeza mexe em cinco tabelas e solta vinculos
      // entre elas. Interrompida no meio, deixaria contas apontando para
      // lancamentos que ja sairam.
      final resultado = await db.transaction(
        (txn) => limparHistoricoAnteriorA(
          txn,
          corte: _corte,
          manterDebitosVigentes: _manterVigentes,
        ),
      );

      if (!mounted) return;
      setState(() {
        _resultado = resultado;
        _confirmacao.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = '$e');
    } finally {
      if (mounted) setState(() => _rodando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Limpar histórico')),
      drawer: const AppDrawer(currentRoute: LimparHistoricoPage.routeName),
      body: ListView(
        padding: listViewPaddingWithBottomInset(
          context,
          const EdgeInsets.fromLTRB(16, 16, 16, 16),
        ),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('O que será feito', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  const Text(
                    'Lançamentos, contas a pagar, faturas e mesas fechadas '
                    'anteriores à data escolhida são apagados. Contas '
                    'bancárias, cartões, despesas fixas e os cadastros em '
                    'geral continuam como estão.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              title: const Text('Apagar o que for anterior a'),
              subtitle: Text(_data.format(_corte)),
              trailing: const Icon(Icons.calendar_today_outlined),
              onTap: _rodando ? null : _escolherData,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: SwitchListTile(
              value: _manterVigentes,
              onChanged:
                  _rodando ? null : (v) => setState(() => _manterVigentes = v),
              title: const Text('Manter débitos vigentes'),
              subtitle: const Text(
                'Uma parcela antiga que ainda vai vencer continua sendo uma '
                'dívida: desligado, ela some do aplicativo junto com o resto.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Para liberar o botão, digite $_palavraConfirmacao',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _confirmacao,
                    enabled: !_rodando,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Confirmação',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: (_liberado && !_rodando) ? _limpar : null,
            icon:
                _rodando
                    ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                    : const Icon(Icons.delete_forever_outlined),
            label: Text(_rodando ? 'Apagando...' : 'Limpar histórico agora'),
            style: FilledButton.styleFrom(
              backgroundColor: cs.error,
              foregroundColor: cs.onError,
              minimumSize: const Size.fromHeight(48),
            ),
          ),
          if (_erro != null) ...[
            const SizedBox(height: 16),
            Card(
              color: cs.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Não consegui limpar: $_erro',
                  style: TextStyle(color: cs.onErrorContainer),
                ),
              ),
            ),
          ],
          if (_resultado != null) ...[
            const SizedBox(height: 16),
            _cartaoResultado(_resultado!, theme),
          ],
        ],
      ),
    );
  }

  Widget _cartaoResultado(ResultadoLimpeza r, ThemeData theme) {
    final linhas = <String>[
      'Lançamentos removidos: ${r.lancamentosRemovidos}',
      'Contas a pagar removidas: ${r.contasRemovidas}',
      if (r.contasMantidas > 0)
        'Contas mantidas por estarem em aberto: ${r.contasMantidas}',
      'Faturas removidas: ${r.faturasRemovidas}',
      'Mesas removidas: ${r.mesasRemovidas}',
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              r.nadaParaApagar
                  ? 'Não havia nada anterior a ${_data.format(r.corte)}'
                  : 'Pronto. Histórico anterior a ${_data.format(r.corte)} '
                      'apagado.',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            for (final l in linhas) Text(l),
          ],
        ),
      ),
    );
  }
}
