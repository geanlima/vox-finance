import 'package:flutter/material.dart';

/// A tela que o app mostra enquanto ainda não tem o que mostrar.
///
/// O boot do Vox Finance passa por três esperas em sequência, e as três
/// apareciam como um `CircularProgressIndicator` solto num `Scaffold` sem
/// tema — ou, pior, como a tela branca do splash nativo:
///
/// 1. `main()` — banco, Firebase, notificações e backup;
/// 2. `AppGatePage` — restauração da sessão, que espera **até 12 segundos**
///    pelo Firebase num cold start;
/// 3. `VoxFinanceApp` — carregamento do locale `pt_BR`.
///
/// Meio minuto de tela branca sem uma palavra é tempo suficiente para alguém
/// achar que o app travou. Daí a [mensagem]: ela não acelera nada, mas diz o
/// que está acontecendo.
class VoxLoading extends StatelessWidget {
  const VoxLoading({super.key, required this.mensagem});

  /// O que está sendo feito agora, do ponto de vista de quem espera —
  /// "Restaurando sua sessão", não "Inicializando FirebaseAuth".
  final String mensagem;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: cs.surface,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Icon(
                    Icons.savings_outlined,
                    size: 38,
                    color: cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 20),
                Text('Vox Finance', style: tt.titleLarge),
                const SizedBox(height: 28),
                SizedBox(
                  width: 180,
                  child: LinearProgressIndicator(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  mensagem,
                  textAlign: TextAlign.center,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
