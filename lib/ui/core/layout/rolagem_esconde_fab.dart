import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

/// Esconde o FAB enquanto a lista rola para baixo e o traz de volta ao rolar
/// para cima.
///
/// Um FAB flutuante tapa uns 90x90px de conteúdo o tempo todo, e nas listas
/// deste app esse canto é justamente onde ficam os valores alinhados à direita:
/// em Contas a pagar ele cobria o "(3x de R$ 146,20)" de um parcelamento. O
/// `list_scroll_padding.dart` já resolve o **fim** da lista; isto resolve o
/// meio, que é onde a pessoa passa o tempo.
///
/// Envolve o `Scaffold` inteiro, e não o FAB, porque as
/// [UserScrollNotification] sobem do corpo da tela até aqui — o FAB é irmão do
/// corpo, não ancestral dele, então um listener em volta do botão não veria
/// rolagem nenhuma.
///
/// ```dart
/// RolagemEscondeFab(
///   child: Scaffold(
///     body: ListView(...),
///     floatingActionButton: FabOcultavel(
///       child: FloatingActionButton(onPressed: ..., child: ...),
///     ),
///   ),
/// )
/// ```
class RolagemEscondeFab extends StatefulWidget {
  const RolagemEscondeFab({super.key, required this.child});

  final Widget child;

  @override
  State<RolagemEscondeFab> createState() => _RolagemEscondeFabState();
}

class _RolagemEscondeFabState extends State<RolagemEscondeFab> {
  final ValueNotifier<bool> _visivel = ValueNotifier<bool>(true);

  @override
  void dispose() {
    _visivel.dispose();
    super.dispose();
  }

  bool _aoRolar(UserScrollNotification n) {
    // `depth > 0` é uma lista aninhada (ex.: a lista de métricas dentro do
    // card de Orçamento). Só a rolagem da lista principal mexe no botão.
    if (n.depth != 0) return false;

    if (n.direction == ScrollDirection.reverse) {
      _visivel.value = false;
    } else if (n.direction == ScrollDirection.forward) {
      _visivel.value = true;
    }
    return false; // não consome: quem mais quiser ouvir, ouve.
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<UserScrollNotification>(
      onNotification: _aoRolar,
      child: _EscopoFab(visivel: _visivel, child: widget.child),
    );
  }
}

class _EscopoFab extends InheritedWidget {
  const _EscopoFab({required this.visivel, required super.child});

  final ValueNotifier<bool> visivel;

  @override
  bool updateShouldNotify(_EscopoFab oldWidget) =>
      visivel != oldWidget.visivel;
}

/// O FAB que obedece ao [RolagemEscondeFab] acima dele.
///
/// Sem esse ancestral ele se comporta como um FAB comum e nunca some, de modo
/// que dá para adotar tela a tela sem quebrar as que ainda não foram.
class FabOcultavel extends StatelessWidget {
  const FabOcultavel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final escopo = context.dependOnInheritedWidgetOfExactType<_EscopoFab>();
    if (escopo == null) return child;

    return ValueListenableBuilder<bool>(
      valueListenable: escopo.visivel,
      builder: (context, visivel, filho) {
        return AnimatedSlide(
          offset: visivel ? Offset.zero : const Offset(0, 1.6),
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: visivel ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            // Escondido ele continua ocupando o mesmo espaço no layout; sem
            // isto, um toque naquele canto ainda acionaria o botão invisível.
            child: IgnorePointer(ignoring: !visivel, child: filho),
          ),
        );
      },
      child: child,
    );
  }
}
