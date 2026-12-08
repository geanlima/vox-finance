import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'package:vox_finance/sync/sync.dart';
import 'package:vox_finance/ui/core/layout/list_scroll_padding.dart';
import 'package:vox_finance/ui/core/service/importacao/conciliacao_service.dart';
import 'package:vox_finance/ui/core/service/importacao/leitor_extrato.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';
import 'package:vox_finance/ui/data/models/cartao_credito.dart';
import 'package:vox_finance/ui/data/models/conta_bancaria.dart';
import 'package:vox_finance/ui/data/modules/cartoes_credito/cartao_credito_repository.dart';
import 'package:vox_finance/ui/data/modules/contas_bancarias/conta_bancaria_repository.dart';
import 'package:vox_finance/ui/data/service/db_service.dart';
import 'package:vox_finance/ui/pages/importacao/widgets/folha_conferencia_extrato.dart';
import 'package:vox_finance/ui/widgets/app_drawer.dart';

/// Importa extrato de conta e fatura de cartao a partir de arquivo OFX ou CSV.
///
/// **Por que esta tela existe.** Ate aqui todo lancamento era digitado -- a
/// mao, por voz ou por foto de comprovante. Quem atrasa uma semana acumula uma
/// divida de digitacao que nao se paga mais, e e ai que o app e abandonado.
/// Todo banco brasileiro exporta extrato, e um arquivo resolve a semana toda.
///
/// **Onde esta a cautela.** O arquivo nao grava nada sozinho: ele passa pela
/// conciliacao e depois pela folha de conferencia, igual a importacao de
/// cardapio por foto. Extrato e grande -- duzentas linhas num mes -- e
/// duplicar duzentas linhas e um estrago que ninguem desfaz a mao.
class ImportarExtratoPage extends StatefulWidget {
  static const String routeName = '/importar-extrato';

  const ImportarExtratoPage({super.key});

  @override
  State<ImportarExtratoPage> createState() => _ImportarExtratoPageState();
}

/// Para onde os lancamentos vao.
enum _TipoDestino { conta, cartao }

class _ImportarExtratoPageState extends State<ImportarExtratoPage> {
  final _contasRepo = ContaBancariaRepository();
  final _cartoesRepo = CartaoCreditoRepository();

  bool _carregando = true;
  bool _trabalhando = false;
  String? _erro;

  List<ContaBancaria> _contas = const [];
  List<CartaoCredito> _cartoes = const [];

  _TipoDestino _tipoDestino = _TipoDestino.conta;
  int? _idConta;
  int? _idCartao;

  String? _nomeArquivo;
  int? _gravados;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    try {
      final contas = await _contasRepo.getContasBancarias(apenasAtivas: true);
      final cartoes = await _cartoesRepo.getCartoesCredito();
      if (!mounted) return;
      setState(() {
        _contas = contas;
        _cartoes = cartoes;
        _idConta = contas.length == 1 ? contas.first.id : null;
        _idCartao = null;
        _carregando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _erro = 'Não consegui ler as contas e cartões: $e';
        _carregando = false;
      });
    }
  }

  void _aviso(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  bool get _destinoEscolhido =>
      _tipoDestino == _TipoDestino.conta ? _idConta != null : _idCartao != null;

  String get _nomeDestino {
    if (_tipoDestino == _TipoDestino.conta) {
      final conta = _contas.firstWhere(
        (c) => c.id == _idConta,
        orElse: () => ContaBancaria(descricao: '—'),
      );
      return conta.descricao;
    }
    final cartao = _cartoes.firstWhere(
      (c) => c.id == _idCartao,
      orElse: () => CartaoCredito(
        descricao: '—',
        bandeira: '',
        ultimos4Digitos: '',
      ),
    );
    return cartao.descricao;
  }

  /// Le o arquivo escolhido, concilia e abre a conferencia.
  Future<void> _escolherArquivo() async {
    if (!_destinoEscolhido) {
      _aviso('Escolha antes para qual conta ou cartão vai o extrato.');
      return;
    }

    final escolha = await FilePicker.platform.pickFiles(
      // `FileType.any` em vez da lista de extensoes de proposito: no Android a
      // filtragem por extensao esconde arquivo que o gerenciador classificou
      // de outro jeito, e o usuario fica olhando uma pasta vazia com o extrato
      // dentro dela. Quem valida o conteudo e o leitor.
      type: FileType.any,
      allowMultiple: false,
      // Sem isto o arquivo vem so como caminho, e na web nao vem nada.
      withData: true,
    );
    final arquivo = escolha?.files.singleOrNull;
    if (arquivo == null) return;

    setState(() {
      _trabalhando = true;
      _erro = null;
      _gravados = null;
      _nomeArquivo = arquivo.name;
    });

    try {
      final conteudo = await _texto(arquivo);
      if (conteudo == null) {
        setState(() {
          _trabalhando = false;
          _erro = 'Não consegui ler o conteúdo de "${arquivo.name}".';
        });
        return;
      }

      var movimentos = lerExtrato(arquivo.name, conteudo);
      if (_tipoDestino == _TipoDestino.cartao) {
        movimentos = interpretarComoFatura(movimentos);
      }

      if (movimentos.isEmpty) {
        setState(() {
          _trabalhando = false;
          _erro =
              'Não encontrei movimentos em "${arquivo.name}". '
              'O arquivo precisa ser um extrato em OFX (.ofx) ou CSV '
              'exportado pelo banco.';
        });
        return;
      }

      final db = await DbService.instance.db;
      final conciliacao = await conciliarMovimentos(
        db,
        movimentos: movimentos,
        idConta: _tipoDestino == _TipoDestino.conta ? _idConta : null,
        idCartao: _tipoDestino == _TipoDestino.cartao ? _idCartao : null,
      );

      if (!mounted) return;
      setState(() => _trabalhando = false);

      await _conferir(conciliacao);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _trabalhando = false;
        _erro = 'Falha ao ler o arquivo: $e';
      });
    }
  }

  /// O conteudo do arquivo como texto.
  ///
  /// Extrato de banco brasileiro vem em UTF-8 ou em Latin-1, sem dizer qual --
  /// e nenhum dos dois e detectavel com certeza. UTF-8 primeiro, e a queda
  /// para Latin-1 quando a decodificacao falha: ler Latin-1 como UTF-8 lanca
  /// excecao, enquanto o contrario so produz acento errado, e acento errado na
  /// descricao e melhor do que recusar o arquivo.
  Future<String?> _texto(PlatformFile arquivo) async {
    var bytes = arquivo.bytes;
    if (bytes == null && !kIsWeb && arquivo.path != null) {
      bytes = await File(arquivo.path!).readAsBytes();
    }
    if (bytes == null) return null;

    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  }

  /// Abre a folha de conferencia e grava o que o usuario aprovar.
  Future<void> _conferir(ResultadoConciliacao conciliacao) async {
    final aprovados = await showModalBottomSheet<List<MovimentoConciliado>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => FolhaConferenciaExtrato(
        conciliacao: conciliacao,
        nomeDestino: _nomeDestino,
      ),
    );
    if (aprovados == null || aprovados.isEmpty) return;

    setState(() => _trabalhando = true);
    try {
      final db = await DbService.instance.db;

      // Transacao unica: meio extrato importado e o pior estado possivel,
      // porque o usuario nao tem como saber onde a gravacao parou e o que
      // ainda falta.
      final gravados = await db.transaction(
        (txn) => gravarMovimentosImportados(
          txn,
          aprovados: aprovados,
          idConta: _tipoDestino == _TipoDestino.conta ? _idConta : null,
          idCartao: _tipoDestino == _TipoDestino.cartao ? _idCartao : null,
        ),
      );

      // Sem isto o que entrou aqui so subiria na proxima abertura do app, e o
      // extrato importado no celular nao apareceria no navegador.
      Sync.agendar();

      if (!mounted) return;
      setState(() {
        _gravados = gravados;
        _trabalhando = false;
      });
      _aviso('${contar(gravados, 'lançamento', 'lançamentos')} importado'
          '${gravados == 1 ? '' : 's'}.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _trabalhando = false;
        _erro = 'Falha ao gravar: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Importar extrato')),
      drawer: const AppDrawer(currentRoute: ImportarExtratoPage.routeName),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : ListView(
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
                        Text('Como funciona', style: tt.titleMedium),
                        const SizedBox(height: 8),
                        Text(
                          'Baixe o extrato no aplicativo do seu banco em OFX '
                          '(.ofx) ou CSV e escolha o arquivo aqui.\n\n'
                          'Antes de gravar, você confere linha por linha: o '
                          'que já parece lançado vem desmarcado, e o que o '
                          'banco já mandou antes não entra de novo.',
                          style: tt.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text('Para onde vai', style: tt.titleMedium),
                const SizedBox(height: 8),
                SegmentedButton<_TipoDestino>(
                  segments: const [
                    ButtonSegment(
                      value: _TipoDestino.conta,
                      icon: Icon(Icons.account_balance_outlined),
                      label: Text('Conta'),
                    ),
                    ButtonSegment(
                      value: _TipoDestino.cartao,
                      icon: Icon(Icons.credit_card_outlined),
                      label: Text('Cartão'),
                    ),
                  ],
                  selected: {_tipoDestino},
                  onSelectionChanged: (s) => setState(() {
                    _tipoDestino = s.first;
                    _gravados = null;
                    _erro = null;
                  }),
                ),
                const SizedBox(height: 12),
                if (_tipoDestino == _TipoDestino.conta)
                  _seletorConta(tt, cs)
                else
                  _seletorCartao(tt, cs),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _trabalhando ? null : _escolherArquivo,
                  icon: const Icon(Icons.upload_file_outlined),
                  label: Text(
                    _trabalhando ? 'Lendo…' : 'Escolher arquivo do extrato',
                  ),
                ),
                if (_nomeArquivo != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Arquivo: $_nomeArquivo',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
                if (_trabalhando) ...[
                  const SizedBox(height: 16),
                  const Center(child: CircularProgressIndicator()),
                ],
                if (_erro != null) ...[
                  const SizedBox(height: 16),
                  Card(
                    color: cs.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _erro!,
                        style: tt.bodyMedium?.copyWith(
                          color: cs.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                ],
                if (_gravados != null) ...[
                  const SizedBox(height: 16),
                  Card(
                    color: cs.secondaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _gravados == 0
                                ? 'Nada foi importado'
                                : '${contar(_gravados!, 'lançamento', 'lançamentos')} '
                                      'importado${_gravados == 1 ? '' : 's'}',
                            style: tt.titleSmall?.copyWith(
                              color: cs.onSecondaryContainer,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Em $_nomeDestino. Pode importar outro arquivo ou '
                            'conferir na lista de lançamentos.',
                            style: tt.bodySmall?.copyWith(
                              color: cs.onSecondaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _seletorConta(TextTheme tt, ColorScheme cs) {
    if (_contas.isEmpty) {
      return _semDestino(
        tt,
        cs,
        'Você ainda não tem conta bancária cadastrada. '
        'Cadastre uma em Contas bancárias para importar o extrato dela.',
      );
    }
    return DropdownButtonFormField<int>(
      initialValue: _idConta,
      decoration: const InputDecoration(
        labelText: 'Conta bancária',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final c in _contas)
          if (c.id != null)
            DropdownMenuItem(
              value: c.id,
              child: Text(
                c.banco == null || c.banco!.trim().isEmpty
                    ? c.descricao
                    : '${c.descricao} · ${c.banco}',
              ),
            ),
      ],
      onChanged: (v) => setState(() {
        _idConta = v;
        _gravados = null;
      }),
    );
  }

  Widget _seletorCartao(TextTheme tt, ColorScheme cs) {
    if (_cartoes.isEmpty) {
      return _semDestino(
        tt,
        cs,
        'Você ainda não tem cartão cadastrado. '
        'Cadastre um em Cartões de crédito para importar a fatura dele.',
      );
    }
    return DropdownButtonFormField<int>(
      initialValue: _idCartao,
      decoration: const InputDecoration(
        labelText: 'Cartão',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final c in _cartoes)
          if (c.id != null)
            DropdownMenuItem(
              value: c.id,
              child: Text(
                c.ultimos4Digitos.trim().isEmpty
                    ? c.descricao
                    : '${c.descricao} · ${c.ultimos4Digitos}',
              ),
            ),
      ],
      onChanged: (v) => setState(() {
        _idCartao = v;
        _gravados = null;
      }),
    );
  }

  Widget _semDestino(TextTheme tt, ColorScheme cs, String texto) => Card(
    color: cs.surfaceContainerHighest,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        texto,
        style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
      ),
    ),
  );
}
