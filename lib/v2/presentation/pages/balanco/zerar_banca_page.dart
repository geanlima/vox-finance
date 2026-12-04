import 'package:flutter/material.dart';
import 'package:vox_finance/v2/app/di/injector.dart';
import 'package:vox_finance/v2/application/usecases/zerar_banca_usecase.dart';
import 'package:vox_finance/v2/infrastructure/db/db_service_v2.dart';
import 'package:vox_finance/v2/infrastructure/services/zerar_banca_service.dart';

/// Página para zerar a banca (apagar o histórico anterior a uma data).
///
/// Opera sobre o banco V2 (`vox_finance_v2.db`). Como a página é alcançada
/// pelo drawer da shell V1, onde o [InjectorV2] pode nunca ter sido
/// inicializado, o banco é resolvido de forma assíncrona: usa o do injector
/// quando já existe e, caso contrário, abre uma instância própria.
class ZerarBancaPage extends StatefulWidget {
  /// Banco já aberto. Quando omitido, a página resolve o banco por conta
  /// própria.
  final DbServiceV2? dbService;

  const ZerarBancaPage({
    super.key,
    this.dbService,
  });

  @override
  State<ZerarBancaPage> createState() => _ZerarBancaPageState();
}

class _ZerarBancaPageState extends State<ZerarBancaPage> {
  late Future<ZerarBancaUseCase> _useCaseFuture;

  /// Instância aberta pela própria página, fechada no [dispose]
  DbServiceV2? _dbProprio;

  bool _carregando = false;
  ZerarBancaResult? _resultado;
  DateTime? _dataEscolhida;

  @override
  void initState() {
    super.initState();
    _useCaseFuture = _prepararUseCase();
  }

  @override
  void dispose() {
    _dbProprio?.close();
    super.dispose();
  }

  Future<ZerarBancaUseCase> _prepararUseCase() async {
    final informado = widget.dbService;
    if (informado != null) {
      return ZerarBancaUseCase(ZerarBancaService(informado.db));
    }

    if (InjectorV2.inicializado) {
      return ZerarBancaUseCase(ZerarBancaService(InjectorV2.db.db));
    }

    final proprio = DbServiceV2();
    await proprio.openAndMigrate();
    _dbProprio = proprio;
    return ZerarBancaUseCase(ZerarBancaService(proprio.db));
  }

  /// Senha pedida antes de apagar o histórico.
  ///
  /// Isto é uma trava contra o toque acidental, **não é segurança**: a senha
  /// vai em texto puro dentro do APK e qualquer um que abra o arquivo a lê.
  /// Serve para o que precisa servir — ninguém zera o histórico sem querer.
  static const String _senhaConfirmacao = '123456';

  Future<void> _executarZeroBanca(ZerarBancaUseCase useCase) async {
    final dataEscolhida = _dataEscolhida;
    final senhaCtrl = TextEditingController();

    // Confirmação: a senha é o próprio "tem certeza?". Enquanto ela não
    // confere, o botão destrutivo fica desabilitado.
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return StatefulBuilder(
          builder: (ctx, setStateDialog) {
            final senhaOk = senhaCtrl.text == _senhaConfirmacao;
            return AlertDialog(
              title: const Text('Limpar histórico'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Tem certeza que deseja apagar o histórico financeiro?',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Data de referência: ${dataEscolhida != null ? _formatarDataIso(dataEscolhida) : 'Hoje'}',
                      style: const TextStyle(fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Será feito:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '✓ Apagar movimentos e ganhos anteriores à data\n'
                      '✓ Apagar parcelamentos e despesas de meses anteriores\n'
                      '✓ Manter os débitos do mês de referência em diante\n'
                      '✓ Zerar o saldo acumulado até a data',
                      style: TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Esta ação não pode ser desfeita.',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: cs.error,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: senhaCtrl,
                      obscureText: true,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setStateDialog(() {}),
                      onSubmitted: (_) {
                        if (senhaOk) Navigator.pop(ctx, true);
                      },
                      decoration: const InputDecoration(
                        labelText: 'Senha',
                        helperText: 'Digite a senha para liberar o botão',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed:
                      senhaOk ? () => Navigator.pop(ctx, true) : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: cs.error,
                    foregroundColor: cs.onError,
                  ),
                  child: const Text('Limpar histórico'),
                ),
              ],
            );
          },
        );
      },
    ) ?? false;

    senhaCtrl.dispose();

    if (!confirmado) return;

    setState(() => _carregando = true);

    try {
      final resultado = await useCase.execute(
        dataInicio: dataEscolhida != null
            ? _formatarDataIso(dataEscolhida)
            : null,
      );

      if (!mounted) return;
      setState(() {
        _resultado = resultado;
        _carregando = false;
      });

      // Mostrar sucesso
      _mostrarSucesso(resultado);
    } catch (e) {
      if (!mounted) return;
      setState(() => _carregando = false);
      _mostrarErro(e.toString());
    }
  }

  void _mostrarSucesso(ZerarBancaResult resultado) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('✅ Sucesso'),
        content: Text(resultado.mensagem),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              // Voltar para página anterior
              Navigator.pop(context);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _mostrarErro(String mensagem) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Erro: $mensagem'),
        backgroundColor: Colors.red,
      ),
    );
  }

  String _formatarDataIso(DateTime data) {
    return data.toIso8601String().split('T')[0];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Limpar histórico'),
        elevation: 0,
      ),
      body: FutureBuilder<ZerarBancaUseCase>(
        future: _useCaseFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return _erroDeBanco(snapshot.error.toString());
          }

          return _conteudo(snapshot.data!);
        },
      ),
    );
  }

  Widget _erroDeBanco(String mensagem) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, color: Colors.red, size: 48),
            const SizedBox(height: 16),
            const Text(
              'Não foi possível abrir o banco de dados',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              mensagem,
              style: const TextStyle(fontSize: 13),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () {
                setState(() => _useCaseFuture = _prepararUseCase());
              },
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _conteudo(ZerarBancaUseCase useCase) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Card de aviso
          Card(
            color: Colors.orange[50],
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.warning, color: Colors.orange[700]),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Limpeza de histórico',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Esta operação apaga o histórico financeiro anterior à data escolhida, mantendo os débitos do mês de referência em diante. Não pode ser desfeita.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Seleção de data
          const Text(
            'Data de Referência',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: () async {
              final data = await showDatePicker(
                context: context,
                initialDate: _dataEscolhida ?? DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime.now(),
              );
              if (data != null) {
                setState(() => _dataEscolhida = data);
              }
            },
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey[300]!),
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.calendar_today, color: Colors.blue),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _dataEscolhida != null
                          ? _formatarDataIso(_dataEscolhida!)
                          : 'Hoje (data atual)',
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // O que será feito
          const Text(
            'O que será feito:',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 12),
          const ListTile(
            leading: Icon(Icons.delete, color: Colors.red),
            title: Text('Apagar histórico anterior'),
            subtitle: Text(
              'Movimentos e ganhos antes da data, e parcelamentos e despesas de meses anteriores, serão apagados',
            ),
            contentPadding: EdgeInsets.zero,
          ),
          const ListTile(
            leading: Icon(Icons.check_circle, color: Colors.green),
            title: Text('Manter débitos vigentes'),
            subtitle: Text(
              'Parcelamentos e despesas do mês de referência em diante são preservados, inclusive as parcelas futuras',
            ),
            contentPadding: EdgeInsets.zero,
          ),
          const ListTile(
            leading: Icon(Icons.account_balance, color: Colors.blue),
            title: Text('Zerar saldo acumulado'),
            subtitle: Text(
              'O saldo acumulado até a data de referência passa a ser zero; lançamentos a partir dela continuam valendo',
            ),
            contentPadding: EdgeInsets.zero,
          ),
          const SizedBox(height: 32),

          // Botão de ação
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed:
                  _carregando ? null : () => _executarZeroBanca(useCase),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                // Sem isto o texto herda a cor primária do tema (verde) e
                // fica ilegível sobre o vermelho.
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: _carregando
                  ? const SizedBox(
                      height: 24,
                      width: 24,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text(
                      'Limpar histórico agora',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 16),

          // Resultado
          if (_resultado != null) ...[
            Card(
              color: Colors.green[50],
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '✅ Operação Concluída',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.green,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('Data de referência: ${_resultado!.dataZerada}'),
                    Text(
                      'Movimentos removidos: ${_resultado!.movimentosDeletados}',
                    ),
                    Text(
                      'Parcelamentos mantidos: ${_resultado!.parcelamentosMantidos}',
                    ),
                    Text(
                      'Parcelamentos removidos: ${_resultado!.parcelamentosRemovidos}',
                    ),
                    Text(
                      'Despesas fixas removidas: ${_resultado!.despesasFixasRemovidas}',
                    ),
                    Text(
                      'Despesas variáveis removidas: ${_resultado!.despesasVariaveisRemovidas}',
                    ),
                    Text('Ganhos removidos: ${_resultado!.ganhosRemovidos}'),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
