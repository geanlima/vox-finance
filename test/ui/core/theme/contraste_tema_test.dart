import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/ui/core/theme/app_theme.dart';

/// Garante que o texto do app continue legível se alguém mexer no tema.
///
/// Em 2026-12-04 o usuário mandou um print do tema escuro em que a data de um
/// lançamento era invisível: o código usava `Colors.black45` literal, que sobre
/// o card escuro dá **1,03:1** de contraste. O mínimo do WCAG AA para texto
/// normal é 4,5:1.
///
/// Trocar o literal pelos papéis do `ColorScheme` resolveu o caso, mas não
/// impede o próximo: basta alguém mudar o `AppTheme.seed`, ou redefinir
/// `surface`, para o texto voltar a sumir — e isso não aparece em nenhum teste
/// de widget, só no olho de quem abre o app. Este teste trava essa porta.
void main() {
  group('contraste do tema', () {
    // Pares que realmente aparecem juntos na tela. Não vale testar todas as
    // combinações do ColorScheme: a maioria nunca se encosta, e um teste que
    // falha por um par impossível só ensina a ignorá-lo.
    void verificaEsquema(String nome, ColorScheme cs) {
      final pares = <String, List<Color>>{
        'onSurface sobre surface': [cs.onSurface, cs.surface],
        'onSurfaceVariant sobre surface': [cs.onSurfaceVariant, cs.surface],
        'onSurface sobre surfaceContainer': [
          cs.onSurface,
          cs.surfaceContainer,
        ],
        'onSurfaceVariant sobre surfaceContainerHighest': [
          cs.onSurfaceVariant,
          cs.surfaceContainerHighest,
        ],
        'onPrimary sobre primary': [cs.onPrimary, cs.primary],
        'onPrimaryContainer sobre primaryContainer': [
          cs.onPrimaryContainer,
          cs.primaryContainer,
        ],
        'onSecondaryContainer sobre secondaryContainer': [
          cs.onSecondaryContainer,
          cs.secondaryContainer,
        ],
        'onError sobre error': [cs.onError, cs.error],
        'error sobre surface': [cs.error, cs.surface],
      };

      pares.forEach((descricao, cores) {
        test('$nome — $descricao passa em 4,5:1', () {
          final razao = _contraste(cores[0], cores[1]);
          expect(
            razao,
            greaterThanOrEqualTo(4.5),
            reason: '$descricao ficou em ${razao.toStringAsFixed(2)}:1, '
                'abaixo do mínimo AA de 4,5:1. Se o seed do tema mudou, '
                'escolha outro ou sobrescreva este papel.',
          );
        });
      });
    }

    verificaEsquema('claro', AppTheme.lightScheme);
    verificaEsquema('escuro', AppTheme.darkScheme);

    // As cores semânticas não vêm do `fromSeed`: são escritas à mão em
    // `VoxCores`, e por isso é ainda mais fácil alguém trocar por um tom que
    // não enxerga. Receita e atenção aparecem como texto sobre o card.
    test('claro — VoxCores sobre surface passam em 4,5:1', () {
      final cs = AppTheme.lightScheme;
      expect(_contraste(VoxCores.light.receita, cs.surface),
          greaterThanOrEqualTo(4.5),
          reason: 'VoxCores.light.receita ficou ilegível sobre o card.');
      expect(_contraste(VoxCores.light.atencao, cs.surface),
          greaterThanOrEqualTo(4.5),
          reason: 'VoxCores.light.atencao ficou ilegível sobre o card.');
    });

    test('escuro — VoxCores sobre surface passam em 4,5:1', () {
      final cs = AppTheme.darkScheme;
      expect(_contraste(VoxCores.dark.receita, cs.surface),
          greaterThanOrEqualTo(4.5),
          reason: 'VoxCores.dark.receita ficou ilegível sobre o card.');
      expect(_contraste(VoxCores.dark.atencao, cs.surface),
          greaterThanOrEqualTo(4.5),
          reason: 'VoxCores.dark.atencao ficou ilegível sobre o card.');
    });

    // O caso concreto que originou tudo isto, como regressão explícita.
    test('o preto literal que causou o bug seria reprovado', () {
      final razao =
          _contraste(const Color(0x73000000), AppTheme.darkScheme.surface);
      expect(razao, lessThan(4.5),
          reason: 'Se isto passar, o teste parou de medir o que deveria.');
    });
  });
}

/// Razão de contraste do WCAG 2.1 entre duas cores.
///
/// [frente] é composta sobre [fundo] antes da conta: sem isso, um preto a 45%
/// de opacidade seria medido como preto puro e **passaria** justamente no caso
/// que queremos pegar.
double _contraste(Color frente, Color fundo) {
  final composta = Color.alphaBlend(frente, fundo);
  final a = _luminancia(composta);
  final b = _luminancia(fundo);
  final claro = math.max(a, b);
  final escuro = math.min(a, b);
  return (claro + 0.05) / (escuro + 0.05);
}

/// Luminância relativa, conforme a definição do WCAG.
double _luminancia(Color c) {
  double canal(double v) {
    final s = v / 255.0;
    return s <= 0.03928 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4) as double;
  }

  // ignore: deprecated_member_use
  return 0.2126 * canal(c.red.toDouble()) +
      // ignore: deprecated_member_use
      0.7152 * canal(c.green.toDouble()) +
      // ignore: deprecated_member_use
      0.0722 * canal(c.blue.toDouble());
}
