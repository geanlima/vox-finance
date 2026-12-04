import 'package:flutter/material.dart';
import 'bootstrap/db_factory/db_factory.dart';
import 'bootstrap/firebase_bootstrap.dart';
import 'package:vox_finance/v2/presentation/pages/gate/app_gate_page.dart';
import 'package:vox_finance/ui/core/nav/app_navigator.dart';
import 'package:vox_finance/sync/sync.dart';
import 'package:vox_finance/ui/core/service/app_parametros_service.dart';
import 'package:vox_finance/ui/core/service/notifications_service.dart';
import 'package:vox_finance/ui/core/service/backup_auto_cloud_service.dart';
import 'package:vox_finance/ui/core/theme/app_theme.dart';
import 'package:vox_finance/ui/widgets/vox_loading.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // `runApp` antes da inicialização, e não depois: os quatro `await` abaixo
  // levam dezenas de segundos num cold start, e enquanto nenhum frame é
  // desenhado o Android segura o splash nativo — a tela branca com o ícone,
  // sem uma palavra, que parecia o app travado. Agora a primeira coisa a
  // aparecer é a tela de carregamento, e a inicialização corre atrás dela.
  runApp(const VoxApp());
}

/// A inicialização pesada, agora depois do primeiro frame.
///
/// A ordem importa: o `databaseFactory` precisa estar configurado antes de
/// qualquer acesso ao banco, e o Firebase antes de qualquer uso de auth. Como
/// o [AppGatePage] só é construído quando este future completa, nada corre
/// antes da hora.
///
/// Cada etapa tem prazo. Sem isso, um plugin que não responde — o
/// `Workmanager().initialize()` pendurado no canal de plataforma, por
/// exemplo — deixa o app parado na tela de carregamento para sempre, e o
/// usuário não tem como saber se é lentidão ou travamento.
Future<void> _inicializar(void Function(String) aoProgredir) async {
  // Essenciais: sem banco e sem Firebase não há app. Se estourarem, o erro
  // sobe e vira a tela de falha, com botão de tentar de novo.
  aoProgredir('Abrindo o banco de dados...');
  await configurarDatabaseFactory()
      .timeout(const Duration(seconds: 20));

  aoProgredir('Conectando sua conta...');
  await FirebaseBootstrap.ensureInitialized()
      .timeout(const Duration(seconds: 20));

  aoProgredir('Lendo a URL de sincronização...');
  await _tentar(_aplicarUrlDeSync());

  // Opcionais: o app funciona sem eles nesta sessão. Falhar aqui não pode
  // impedir alguém de abrir as próprias finanças — só desliga o recurso até
  // a próxima abertura.
  aoProgredir('Preparando notificações...');
  await _tentar(NotificationService.init());

  aoProgredir('Preparando o backup automático...');
  await _tentar(BackupAutoCloudService.initialize());
}

/// A URL salva em Parâmetros substitui a que veio no build.
Future<void> _aplicarUrlDeSync() async {
  final salva = await AppParametrosService.instance.getSyncApiBaseUrl();
  if (salva != null && salva.isNotEmpty) {
    Sync.usarUrl(salva);
  }
}

/// Roda uma etapa não essencial e engole o que der errado, com prazo.
Future<void> _tentar(Future<void> etapa) async {
  try {
    await etapa.timeout(const Duration(seconds: 10));
  } catch (e) {
    debugPrint('Etapa opcional do boot falhou e foi ignorada: $e');
  }
}

class VoxApp extends StatefulWidget {
  const VoxApp({super.key});

  @override
  State<VoxApp> createState() => _VoxAppState();
}

class _VoxAppState extends State<VoxApp> {
  /// Começa nulo e só vira um future depois do primeiro frame.
  ///
  /// Não basta chamar `runApp` antes da inicialização: o
  /// `FirebaseBootstrap.ensureInitialized()` bloqueia a thread de UI (no
  /// emulador em debug, o log mostra "Skipped 1082 frames"), então, se ele
  /// começar no mesmo turno do `build`, nenhum frame chega a ser pintado e o
  /// Android continua segurando o splash nativo. Com o `addPostFrameCallback`
  /// a tela de carregamento é pintada primeiro, e só então o init começa.
  Future<void>? _boot;

  /// Em que etapa o boot está, para a tela de carregamento dizer.
  final ValueNotifier<String> _etapa =
      ValueNotifier<String>('Preparando o app...');

  @override
  void initState() {
    super.initState();
    _agendarBoot();
  }

  @override
  void dispose() {
    _etapa.dispose();
    super.dispose();
  }

  void _agendarBoot() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _boot = _inicializar((msg) {
          if (mounted) _etapa.value = msg;
        });
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: AppNavigator.key,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      home: FutureBuilder<void>(
        future: _boot,
        builder: (context, snap) {
          if (_boot == null ||
              snap.connectionState != ConnectionState.done) {
            return ValueListenableBuilder<String>(
              valueListenable: _etapa,
              builder: (_, etapa, __) => VoxLoading(mensagem: etapa),
            );
          }
          if (snap.hasError) {
            return _FalhaNoBoot(
              erro: '${snap.error}',
              aoTentarDeNovo: () {
                setState(() => _boot = null);
                _agendarBoot();
              },
            );
          }
          return const AppGatePage();
        },
      ),
    );
  }
}

/// Se a inicialização falhar, antes o app ficava no splash branco para sempre.
class _FalhaNoBoot extends StatelessWidget {
  const _FalhaNoBoot({required this.erro, required this.aoTentarDeNovo});

  final String erro;
  final VoidCallback aoTentarDeNovo;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_outlined, size: 48, color: cs.error),
              const SizedBox(height: 12),
              Text('Não consegui iniciar o app', style: tt.titleSmall),
              const SizedBox(height: 4),
              Text(
                erro,
                textAlign: TextAlign.center,
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: aoTentarDeNovo,
                child: const Text('Tentar de novo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
