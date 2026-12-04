import 'package:flutter/material.dart';

/// O que uma tela mostra quando ainda não há nada nela.
///
/// Havia 27 estados vazios em `lib/ui` e 26 deles eram uma linha só:
///
/// ```dart
/// const Center(child: Text('Nenhuma métrica cadastrada.'))
/// ```
///
/// Numa tela de 2000px isso vira uma frase cinza boiando no meio do nada,
/// enquanto a única ação possível é um `+` no canto oposto. A frase também não
/// diz o que é uma métrica nem por que alguém ia querer uma — e o estado vazio
/// costuma ser o **primeiro** contato com a tela.
///
/// A exceção era o `_homeVazia` da Home, que já trazia ícone, título,
/// explicação e botão. Este widget é aquele desenho, extraído.
///
/// ```dart
/// VoxEmptyState(
///   icone: Icons.savings_outlined,
///   titulo: 'Nenhum limite definido',
///   descricao: 'Defina um teto de gasto por categoria ou forma de pagamento '
///       'e o app avisa quando você chegar perto.',
///   rotuloAcao: 'Criar o primeiro limite',
///   onAcao: _abrirForm,
/// )
/// ```
class VoxEmptyState extends StatelessWidget {
  const VoxEmptyState({
    super.key,
    required this.icone,
    required this.titulo,
    required this.descricao,
    this.rotuloAcao,
    this.onAcao,
    this.compacto = false,
  });

  final IconData icone;

  /// Uma frase curta dizendo o que **não** existe ainda. Sem ponto final.
  final String titulo;

  /// Duas linhas no máximo, explicando para que serve a tela. É aqui que a
  /// pessoa descobre o que ela ganha preenchendo isso.
  final String descricao;

  /// O rótulo do botão. Diz a ação ("Criar o primeiro limite"), não o objeto
  /// ("Métricas"). Sem ele e sem [onAcao], o estado vazio é só informativo —
  /// use assim quando a ação já estiver óbvia e perto, como um FAB logo ali.
  final String? rotuloAcao;
  final VoidCallback? onAcao;

  /// Para quando o estado vazio mora dentro de um card, e não ocupando a tela:
  /// ícone menor e menos respiro.
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final temAcao = rotuloAcao != null && onAcao != null;

    return Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 24,
            vertical: compacto ? 16 : 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icone,
                size: compacto ? 32 : 48,
                color: cs.onSurfaceVariant,
              ),
              SizedBox(height: compacto ? 8 : 12),
              Text(
                titulo,
                textAlign: TextAlign.center,
                style: tt.titleSmall,
              ),
              const SizedBox(height: 4),
              // `ConstrainedBox` para a explicação não virar uma linha só,
              // larga demais para o olho acompanhar, num tablet ou na
              // horizontal.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Text(
                  descricao,
                  textAlign: TextAlign.center,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              if (temAcao) ...[
                SizedBox(height: compacto ? 12 : 20),
                FilledButton(onPressed: onAcao, child: Text(rotuloAcao!)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
