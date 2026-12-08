import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Cores com significado que o [ColorScheme] do Material 3 não tem slot para.
///
/// O M3 só oferece `error` como cor semântica. Um app financeiro precisa de
/// mais duas — "deu certo" e "atenção" — e sem um lugar para elas o código
/// acaba espalhando `Colors.green.shade700` e `Colors.orange.shade800` pelas
/// telas, que é o que estava acontecendo aqui (~120 ocorrências em `lib/ui`).
///
/// A regra de uso, para não voltar ao que era:
///
/// | cor                      | significa                                    |
/// |--------------------------|----------------------------------------------|
/// | `onSurface` (nada daqui) | **todo valor**, por padrão                   |
/// | [receita]                | entrada de dinheiro — só receita             |
/// | `colorScheme.error`      | **atraso** — vencido. Nunca "pendente", nunca R$ 0,00 |
/// | [atencao]                | perto do limite — métrica ≥ alertaPct1       |
///
/// Uso: `Theme.of(context).extension<VoxCores>()!` ou `VoxCores.of(context)`.
@immutable
class VoxCores extends ThemeExtension<VoxCores> {
  const VoxCores({
    required this.receita,
    required this.receitaContainer,
    required this.onReceitaContainer,
    required this.atencao,
    required this.atencaoContainer,
    required this.onAtencaoContainer,
  });

  /// Entrada de dinheiro. Só isso — nunca "total", nunca saldo positivo de dívida.
  final Color receita;
  final Color receitaContainer;
  final Color onReceitaContainer;

  /// Perto de estourar um limite. Não é erro, não é atraso.
  final Color atencao;
  final Color atencaoContainer;
  final Color onAtencaoContainer;

  /// Nunca estoura: um `Theme` que não seja o do app (um `MaterialApp` de
  /// teste, um `Theme` local envolvendo um diálogo) simplesmente não tem a
  /// extensão, e aí vale o par padrão do brilho atual. Com `!` aqui, qualquer
  /// tela montada sob outro tema caía com "Null check operator used on a null
  /// value" — foi o que o `widget_test` pegou.
  static VoxCores of(BuildContext context) {
    final tema = Theme.of(context);
    return tema.extension<VoxCores>() ??
        (tema.brightness == Brightness.dark ? dark : light);
  }

  static const VoxCores light = VoxCores(
    receita: Color(0xFF1E6B45),
    receitaContainer: Color(0xFFD7EEE1),
    onReceitaContainer: Color(0xFF07371F),
    atencao: Color(0xFF8A5100),
    atencaoContainer: Color(0xFFFFDDB6),
    onAtencaoContainer: Color(0xFF2C1700),
  );

  static const VoxCores dark = VoxCores(
    receita: Color(0xFF7FD6A6),
    receitaContainer: Color(0xFF14512F),
    onReceitaContainer: Color(0xFFD7EEE1),
    atencao: Color(0xFFF2BE78),
    atencaoContainer: Color(0xFF653D00),
    onAtencaoContainer: Color(0xFFFFDDB6),
  );

  @override
  VoxCores copyWith({
    Color? receita,
    Color? receitaContainer,
    Color? onReceitaContainer,
    Color? atencao,
    Color? atencaoContainer,
    Color? onAtencaoContainer,
  }) {
    return VoxCores(
      receita: receita ?? this.receita,
      receitaContainer: receitaContainer ?? this.receitaContainer,
      onReceitaContainer: onReceitaContainer ?? this.onReceitaContainer,
      atencao: atencao ?? this.atencao,
      atencaoContainer: atencaoContainer ?? this.atencaoContainer,
      onAtencaoContainer: onAtencaoContainer ?? this.onAtencaoContainer,
    );
  }

  @override
  VoxCores lerp(ThemeExtension<VoxCores>? other, double t) {
    if (other is! VoxCores) return this;
    return VoxCores(
      receita: Color.lerp(receita, other.receita, t)!,
      receitaContainer:
          Color.lerp(receitaContainer, other.receitaContainer, t)!,
      onReceitaContainer:
          Color.lerp(onReceitaContainer, other.onReceitaContainer, t)!,
      atencao: Color.lerp(atencao, other.atencao, t)!,
      atencaoContainer:
          Color.lerp(atencaoContainer, other.atencaoContainer, t)!,
      onAtencaoContainer:
          Color.lerp(onAtencaoContainer, other.onAtencaoContainer, t)!,
    );
  }
}

class AppTheme {
  AppTheme._();

  // ============================================================
  //  A COR DA MARCA
  // ============================================================

  /// Verde petróleo. Única cor escolhida à mão no app inteiro — todo o resto
  /// (secondary, tertiary, os containers, as bordas, os trilhos) é derivado
  /// dela pelo [ColorScheme.fromSeed].
  ///
  /// Isso não é purismo. O esquema anterior listava seis cores literais e
  /// deixava o resto nos defaults do Material, com dois efeitos colaterais
  /// reais:
  ///
  /// 1. `secondary` tinha exatamente o mesmo valor de `primary`. O trilho do
  ///    [LinearProgressIndicator] do M3 sai de `secondary` e o preenchimento
  ///    de `primary`, então a barra dos parcelamentos ficava de uma cor só e
  ///    aparecia cheia sempre — "2/10 pagas" com a barra em 100%.
  /// 2. `tertiary` nunca foi definida e caía no baseline do Material (um
  ///    rosa-amarronzado), que acabou virando a cor do card de Lembretes na
  ///    Home sem ninguém ter escolhido.
  ///
  /// Trocar esta constante troca o app inteiro, nos dois temas.
  static const Color seed = Color(0xFF006E5F);

  static final ColorScheme _lightBase = ColorScheme.fromSeed(seedColor: seed);
  static final ColorScheme _darkBase = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: Brightness.dark,
  );

  /// `surface` é redefinida de propósito para significar **"a cor de um card"**.
  ///
  /// No M3 puro o card sai de `surfaceContainerLow` e `surface` é o fundo da
  /// tela. Aqui está invertido porque há 13 lugares em `lib/ui` que pintam
  /// `Card(color: cs.surface)` na mão; enquanto eles existirem, `surface`
  /// precisa ser a cor do card, ou no tema escuro o card fica mais escuro que
  /// o fundo e some. O fundo da tela vem de [_fundo].
  ///
  /// Quando essas 13 chamadas forem embora (elas só repetem o que o
  /// `cardTheme` já faz), dá para voltar ao padrão do M3 e apagar isto.
  static final ColorScheme lightScheme =
      _lightBase.copyWith(surface: const Color(0xFFFFFFFF));
  static final ColorScheme darkScheme =
      _darkBase.copyWith(surface: _darkBase.surfaceContainer);

  /// Fundo da tela — um degrau de distância do card, em cada tema.
  static Color _fundo(ColorScheme cs) => cs.brightness == Brightness.dark
      ? _darkBase.surface
      : _lightBase.surfaceContainerLow;

  // ============================================================
  //  ESCALA TIPOGRÁFICA
  // ============================================================

  /// Uma escala curta, para substituir os 316 `fontSize` escritos à mão em
  /// `lib/ui` (17 valores distintos, 130 deles com 12px ou menos).
  ///
  /// Duas decisões que valem explicar:
  ///
  /// **Nada passa de w600.** O app tinha 266 textos em peso 700 ou mais contra
  /// um único em 400. Quando tudo é negrito, nada se destaca. Com o corpo em
  /// 400, o w600 já separa título de texto sem precisar de w800.
  ///
  /// **Dígitos tabulares em tudo.** Em Roboto os algarismos proporcionais têm
  /// larguras diferentes, então valores empilhados numa coluna não alinham na
  /// vírgula. [FontFeature.tabularFigures] resolve, e num app que é quase todo
  /// número compensa aplicar globalmente em vez de caso a caso.
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  static const TextTheme _textTheme = TextTheme(
    // Valor hero — o "sobrou no mês".
    displayLarge: TextStyle(
        fontSize: 48, fontWeight: FontWeight.w600, height: 1.12,
        letterSpacing: -1, fontFeatures: _tabular),
    displayMedium: TextStyle(
        fontSize: 38, fontWeight: FontWeight.w600, height: 1.15,
        letterSpacing: -0.6, fontFeatures: _tabular),
    displaySmall: TextStyle(
        fontSize: 32, fontWeight: FontWeight.w600, height: 1.18,
        letterSpacing: -0.4, fontFeatures: _tabular),

    headlineLarge: TextStyle(
        fontSize: 28, fontWeight: FontWeight.w600, height: 1.22,
        letterSpacing: -0.3, fontFeatures: _tabular),
    headlineMedium: TextStyle(
        fontSize: 24, fontWeight: FontWeight.w600, height: 1.25,
        letterSpacing: -0.2, fontFeatures: _tabular),
    headlineSmall: TextStyle(
        fontSize: 21, fontWeight: FontWeight.w600, height: 1.28,
        fontFeatures: _tabular),

    // Títulos de tela, de card, e valor dentro de lista.
    titleLarge: TextStyle(
        fontSize: 20, fontWeight: FontWeight.w600, height: 1.3,
        fontFeatures: _tabular),
    titleMedium: TextStyle(
        fontSize: 16, fontWeight: FontWeight.w600, height: 1.35,
        letterSpacing: 0.1, fontFeatures: _tabular),
    titleSmall: TextStyle(
        fontSize: 15, fontWeight: FontWeight.w600, height: 1.35,
        letterSpacing: 0.1, fontFeatures: _tabular),

    // Corpo.
    bodyLarge: TextStyle(
        fontSize: 16, fontWeight: FontWeight.w400, height: 1.45,
        letterSpacing: 0.15, fontFeatures: _tabular),
    bodyMedium: TextStyle(
        fontSize: 14, fontWeight: FontWeight.w400, height: 1.45,
        letterSpacing: 0.2, fontFeatures: _tabular),
    // 13, e não os 12 do padrão: era aqui que vinha boa parte do texto ilegível.
    bodySmall: TextStyle(
        fontSize: 13, fontWeight: FontWeight.w400, height: 1.4,
        letterSpacing: 0.2, fontFeatures: _tabular),

    labelLarge: TextStyle(
        fontSize: 14, fontWeight: FontWeight.w600, height: 1.3,
        letterSpacing: 0.1, fontFeatures: _tabular),
    labelMedium: TextStyle(
        fontSize: 12, fontWeight: FontWeight.w500, height: 1.3,
        letterSpacing: 0.4, fontFeatures: _tabular),
    // Micro-rótulo em caixa alta: "TOTAL EM ABERTO".
    labelSmall: TextStyle(
        fontSize: 11, fontWeight: FontWeight.w500, height: 1.3,
        letterSpacing: 0.6, fontFeatures: _tabular),
  );

  // ============================================================
  //  TEMAS
  // ============================================================

  static ThemeData lightTheme = _build(lightScheme, VoxCores.light);
  static ThemeData darkTheme = _build(darkScheme, VoxCores.dark);

  static ThemeData _build(ColorScheme cs, VoxCores vox) {
    final escuro = cs.brightness == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      brightness: cs.brightness,
      colorScheme: cs,
      textTheme: _textTheme,
      extensions: <ThemeExtension<dynamic>>[vox],

      scaffoldBackgroundColor: _fundo(cs),
      canvasColor: cs.surface,

      // ---------------- AppBar ----------------
      // Era uma faixa de `primary` saturado em todas as telas — Material 2.
      // No M3 a barra fica na cor da superfície, o que deixa a cor primária
      // livre para significar "ação" em vez de significar "topo".
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        surfaceTintColor: cs.surfaceTint,
        elevation: 0,
        scrolledUnderElevation: 2,
        centerTitle: false,
        titleTextStyle: _textTheme.titleLarge!.copyWith(color: cs.onSurface),
        iconTheme: IconThemeData(color: cs.onSurfaceVariant, size: 24),
        actionsIconTheme: IconThemeData(color: cs.onSurfaceVariant, size: 24),
        // Sem `statusBarColor: transparent` o Android desenha um véu cinza
        // sobre a barra de status, que com a AppBar clara vira uma faixa
        // cinza costurada no topo do app.
        systemOverlayStyle:
            (escuro ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                .copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: _fundo(cs),
          systemNavigationBarIconBrightness:
              escuro ? Brightness.light : Brightness.dark,
        ),
      ),

      // ---------------- Card ----------------
      // Um estilo só. Antes conviviam cinco: a Home chapada com borda, os
      // lançamentos com sombra e raio 12, contas a pagar elevado, parcelamentos
      // com borda e raio 16, métricas sem card nenhum. O de parcelamentos era
      // o melhor dos cinco e é o que virou padrão aqui.
      cardTheme: CardThemeData(
        color: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: cs.outlineVariant),
        ),
      ),

      // ---------------- Barra de progresso ----------------
      // Explícito de propósito. O trilho padrão do M3 vem de um papel que pode
      // voltar a colidir com `primary` se alguém mexer no esquema; fixando
      // aqui, a barra não tem como mentir de novo.
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: cs.primary,
        linearTrackColor: cs.surfaceContainerHighest,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 8,
      ),

      // O drawer era Material 2 puro: cantos retos, seleção em retângulo
      // full-bleed até a borda, divisores em volta de cada grupo aberto.
      drawerTheme: DrawerThemeData(
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 1,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadiusDirectional.horizontal(
            end: Radius.circular(16),
          ),
        ),
      ),

      // As folhas (`showModalBottomSheet`) estavam cada uma com a sua forma:
      // raio 16 aqui, nada ali, e metade desenhando o próprio "pegador" de
      // 40x4 enquanto a outra metade usava o nativo. Aqui ficam a superfície
      // e o raio padrão; o pegador vem do `showDragHandle: true` na chamada.
      //
      // As folhas que passam `backgroundColor: Colors.transparent` e pintam o
      // próprio cartão por dentro ignoram isto — e são justamente as que
      // precisam de revisão, porque o pegador nativo é desenhado pela folha,
      // não pelo conteúdo, e numa folha transparente ele flutua fora do
      // cartão.
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: cs.surface,
        elevation: 1,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        dragHandleColor: cs.onSurfaceVariant,
      ),

      dividerTheme: DividerThemeData(
        color: cs.outlineVariant,
        thickness: 1,
        space: 1,
      ),

      listTileTheme: ListTileThemeData(
        iconColor: cs.onSurfaceVariant,
        titleTextStyle: _textTheme.bodyLarge!.copyWith(color: cs.onSurface),
        subtitleTextStyle:
            _textTheme.bodySmall!.copyWith(color: cs.onSurfaceVariant),
      ),

      // `primary`, e não `primaryContainer`: com a AppBar agora clara, o FAB é
      // o único elemento cheio de cor da tela e precisa ler como a ação
      // principal. O container pálido some no fundo claro.
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        elevation: 2,
        extendedTextStyle: _textTheme.labelLarge,
      ),

      // ---------------- Campos ----------------
      // O fill saía de uma constante literal (`lightBackground` /
      // `Color(0xFF0D1222)`) e agora sai do esquema, senão ele briga com o
      // card em que o campo está.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cs.surfaceContainerHighest,
        hintStyle: _textTheme.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
        labelStyle: _textTheme.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cs.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cs.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cs.primary, width: 2),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: cs.inverseSurface,
        contentTextStyle:
            _textTheme.bodyMedium!.copyWith(color: cs.onInverseSurface),
        actionTextColor: cs.inversePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}
