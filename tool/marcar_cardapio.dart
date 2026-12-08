// Ferramenta de bancada: roda o parser de cardápio do app sobre uma saída de
// OCR já extraída, e imprime o que ele entendeu, com a região de cada item.
//
// Serve para conferir o pareamento sem celular. O OCR aqui é outro (o do
// Windows), então isto prova a regra de posição, não a leitura do ML Kit.
//
// Uso: dart run tool/marcar_cardapio.dart <ocr.json> <saida.json>
import 'dart:convert';
import 'dart:io';

import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln('uso: dart run tool/marcar_cardapio.dart <ocr.json> <saida.json>');
    exit(2);
  }

  final entrada = jsonDecode(File(args[0]).readAsStringSync()) as Map<String, dynamic>;

  final linhas = [
    for (final l in entrada['linhas'] as List)
      LinhaReconhecida(
        texto: l['texto'] as String,
        esquerda: (l['esquerda'] as num).toDouble(),
        topo: (l['topo'] as num).toDouble(),
        direita: (l['direita'] as num).toDouble(),
        base: (l['base'] as num).toDouble(),
      ),
  ];

  final itens = extrairItensCardapioComRegiao(linhas);

  stdout.writeln('linhas de OCR: ${linhas.length}');
  stdout.writeln('itens pareados: ${itens.length}');
  for (final i in itens) {
    stdout.writeln('  ${i.item.nome.padRight(38)} ${i.item.preco.toStringAsFixed(2)}');
  }

  File(args[1]).writeAsStringSync(jsonEncode({
    'largura': entrada['largura'],
    'altura': entrada['altura'],
    'itens': [
      for (final i in itens)
        {
          'nome': i.item.nome,
          'preco': i.item.preco,
          'esquerda': i.esquerda,
          'topo': i.topo,
          'direita': i.direita,
          'base': i.base,
        },
    ],
  }));
}
