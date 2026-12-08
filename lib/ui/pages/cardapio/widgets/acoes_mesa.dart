import 'package:flutter/material.dart';

import 'package:vox_finance/ui/core/utils/plural.dart';
import 'package:vox_finance/ui/data/models/mesa.dart';
import 'package:vox_finance/ui/data/modules/produtos/mesa_repository.dart';

// Editar e excluir mesa, num lugar só.
//
// Mora fora das telas porque as duas que mexem em mesa — a lista e a mesa
// aberta — oferecem as mesmas ações, e regra de edição duplicada em duas telas
// diverge na primeira correção.
//
// Todas recusam mesa fechada antes de abrir diálogo: o repositório também
// recusa, mas descobrir isso só depois de digitar o nome novo seria uma
// surpresa cara.

/// Renomeia a mesa. Devolve true se mudou algo.
Future<bool> renomearMesa(
  BuildContext context,
  MesaRepository repo,
  Mesa mesa,
) async {
  if (!_podeMexer(context, mesa)) return false;

  final ctrl = TextEditingController(text: mesa.nome);

  final confirmado = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Nome da mesa'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Salvar'),
        ),
      ],
    ),
  );

  final nome = ctrl.text.trim();
  ctrl.dispose();

  if (confirmado != true || nome.isEmpty || nome == mesa.nome) return false;

  return _gravando(context, () async {
    await repo.salvar(mesa.copyWith(nome: nome, atualizadoEm: DateTime.now()));
  });
}

/// Muda a taxa de serviço. Devolve true se mudou algo.
Future<bool> mudarTaxaDaMesa(
  BuildContext context,
  MesaRepository repo,
  Mesa mesa,
) async {
  if (!_podeMexer(context, mesa)) return false;

  final ctrl = TextEditingController(
    text: mesa.taxaServico == 0 ? '' : mesa.taxaServico.toStringAsFixed(0),
  );

  final confirmado = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Taxa de serviço'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Em porcentagem, como vem escrito no cardápio. Deixe vazio se o '
            'lugar não cobra.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Taxa',
              suffixText: '%',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Aplicar'),
        ),
      ],
    ),
  );

  final texto = ctrl.text.replaceAll(',', '.').trim();
  ctrl.dispose();
  if (confirmado != true) return false;

  final taxa = texto.isEmpty ? 0.0 : (double.tryParse(texto) ?? 0);
  if (taxa == mesa.taxaServico) return false;

  return _gravando(context, () async {
    await repo.salvar(
      mesa.copyWith(taxaServico: taxa, atualizadoEm: DateTime.now()),
    );
  });
}

/// Muda por quantas pessoas a conta é dividida. Devolve true se mudou algo.
Future<bool> mudarPessoasDaMesa(
  BuildContext context,
  MesaRepository repo,
  Mesa mesa,
  int pessoas,
) async {
  if (pessoas < 1 || pessoas == mesa.pessoas) return false;
  if (!_podeMexer(context, mesa)) return false;

  return _gravando(context, () async {
    await repo.salvar(
      mesa.copyWith(pessoas: pessoas, atualizadoEm: DateTime.now()),
    );
  });
}

/// Apaga a mesa, confirmando antes. Devolve true se apagou.
Future<bool> excluirMesa(
  BuildContext context,
  MesaRepository repo,
  Mesa mesa, {
  required int quantosItens,
}) async {
  if (!_podeMexer(context, mesa)) return false;

  final confirmado = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Excluir a mesa?'),
      content: Text(
        quantosItens == 0
            ? 'Apaga "${mesa.nome}". Nenhum lançamento é criado.'
            : 'Apaga "${mesa.nome}" e '
                  '${contar(quantosItens, 'item', 'itens')} anotados. '
                  'Nenhum lançamento é criado, e isso não se desfaz.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Excluir'),
        ),
      ],
    ),
  );

  if (confirmado != true) return false;

  return _gravando(context, () async => repo.deletar(mesa.id!));
}

/// A mesa está aberta? Se não, avisa e devolve false.
bool _podeMexer(BuildContext context, Mesa mesa) {
  if (mesa.aberta) return true;
  _avisar(context, const MesaFechadaException().mensagem);
  return false;
}

/// Roda a gravação traduzindo a recusa do repositório em aviso na tela.
///
/// A mesa pode ter fechado em outro aparelho entre esta tela carregar e o
/// usuário tocar no botão — o sync faz isso. Aí a checagem de [_podeMexer]
/// passou com dado velho e quem recusa é o repositório.
Future<bool> _gravando(
  BuildContext context,
  Future<void> Function() acao,
) async {
  try {
    await acao();
    return true;
  } on MesaFechadaException catch (e) {
    if (context.mounted) _avisar(context, e.mensagem);
    return false;
  }
}

void _avisar(BuildContext context, String texto) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
}
