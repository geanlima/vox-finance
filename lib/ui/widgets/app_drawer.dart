// ignore_for_file: deprecated_member_use, use_build_context_synchronously, unnecessary_null_comparison, unused_element

import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vox_finance/sync/sync.dart';
import 'package:vox_finance/ui/core/nav/app_navigator.dart';
import 'package:vox_finance/ui/core/service/firebase_auth_service.dart';
import 'package:vox_finance/ui/core/service/app_version_service.dart';

import 'package:vox_finance/ui/data/models/usuario.dart';
import 'package:vox_finance/ui/data/modules/usuarios/usuario_repository.dart';

import 'package:vox_finance/ui/pages/categorias/categorias_personalizadas_page.dart';
import 'package:vox_finance/ui/pages/categorias/subcategorias_personalizadas_page.dart';
import 'package:vox_finance/ui/pages/metricas/metricas_page.dart';
import 'package:vox_finance/ui/pages/metricas/metricas_analises_page.dart';
import 'package:vox_finance/ui/pages/configuracoes/config_tema_page.dart';
import 'package:vox_finance/ui/pages/configuracoes/parametros_page.dart';
import 'package:vox_finance/ui/pages/configuracoes/sobre_page.dart';
import 'package:vox_finance/ui/pages/integracao/associacao_page.dart';
import 'package:vox_finance/ui/pages/integracao/faturas_cartao_page.dart';
import 'package:vox_finance/ui/pages/faturas_salvas/faturas_salvas_page.dart';
import 'package:vox_finance/ui/pages/settings/backup_restore_cloud_page.dart';
import 'package:vox_finance/ui/pages/parcelamentos/parcelamentos_page.dart';
import 'package:vox_finance/ui/pages/monitoramento_precos/monitoramento_precos_page.dart';
import 'package:vox_finance/ui/pages/importacao/importar_extrato_page.dart';
import 'package:vox_finance/ui/pages/cardapio/estabelecimentos_page.dart';
import 'package:vox_finance/ui/pages/cardapio/mesas_page.dart';
import 'package:vox_finance/ui/pages/planejamentos/planejamentos_despesa_list_page.dart';
import 'package:vox_finance/ui/pages/pessoas_me_devem/pessoas_me_devem_page.dart';
import 'package:vox_finance/ui/pages/comparativo/comparativo_ganhos_gastos_page.dart';
import 'package:vox_finance/ui/pages/previsao/previsao_fluxo_caixa_page.dart';
import 'package:vox_finance/v2/presentation/pages/ia_chat/ia_chat_page.dart';
import 'package:vox_finance/ui/core/utils/plural.dart';

class AppDrawer extends StatefulWidget {
  final String currentRoute;
  const AppDrawer({super.key, required this.currentRoute});

  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  final UsuarioRepository _repoUsuario = UsuarioRepository();

  Usuario? _usuarioLocal;
  fb.User? _usuarioFirebase;
  bool _loadingUser = true;

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  Future<void> _loadUser() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final loginType = sp.getString('loginType'); // 'firebase' | 'local'

      if (loginType == 'firebase') {
        final current = fb.FirebaseAuth.instance.currentUser;
        if (!mounted) return;
        setState(() {
          _usuarioFirebase = current;
          _usuarioLocal = null;
          _loadingUser = false;
        });
        return;
      }

      final usuario = await _repoUsuario.obterPrimeiro();
      if (!mounted) return;
      setState(() {
        _usuarioLocal = usuario;
        _usuarioFirebase = null;
        _loadingUser = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingUser = false);
    }
  }

  void _go(String route) {
    final current = ModalRoute.of(context)?.settings.name;
    if (Navigator.canPop(context)) Navigator.pop(context); // fecha drawer
    if (current == route) return;
    // Evita "duplicar" a Home no stack:
    // Ex.: Home -> Despesas fixas -> (Drawer) Home.
    // Se usarmos pushReplacement aqui, fica uma Home antiga embaixo e o voltar
    // aparenta ter "duas homes". Para a Home, limpamos o stack.
    if (route == '/') {
      Navigator.pushNamedAndRemoveUntil(context, route, (r) => false);
      return;
    }

    Navigator.pushReplacementNamed(context, route);
  }

  Future<void> _trocarVersao() async {
    if (Navigator.canPop(context)) Navigator.pop(context);

    // não desloga, só limpa versão
    await AppVersionService.clearSelectedVersion();

    // volta pro Gate pelo ROOT navigator
    await AppNavigator.goToGateClearingStack();
  }

  /// Dispara uma rodada de sync e conta o que aconteceu.
  ///
  /// Só aparece quando há uma URL de sincronização (a do build ou a salva
  /// em Parâmetros). O sync também roda ao entrar e ao voltar para a frente.
  /// Este botão dispara uma rodada na hora.
  Future<void> _sincronizar() async {
    _snack('Sincronizando...');
    final r = await Sync.agora();
    if (!mounted) return;

    if (!r.ok) {
      _snack('Sync falhou: ${r.erro!.mensagem}');
      return;
    }
    _snack('Sync ok -- subiu ${r.subiu}, baixou ${r.baixou}'
        '${r.conflitos > 0 ? ', ${contar(r.conflitos, 'conflito', 'conflitos')}' : ''}'
        '${r.naFila > 0 ? ', ${r.naFila} esperando pai' : ''}');
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<bool> _confirmReset(String label) async {
    return (await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Confirmar reset do banco'),
            content: Text(
              'Isso vai apagar os dados do banco local ($label). Deseja continuar?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Zerar'),
              ),
            ],
          ),
        )) ??
        false;
  }

  Future<void> _logout() async {
    if (Navigator.canPop(context)) Navigator.pop(context);

    final sp = await SharedPreferences.getInstance();
    final loginType = sp.getString('loginType');

    if (loginType == 'firebase') {
      try {
        await FirebaseAuthService.instance.signOut();
      } catch (_) {}
    }

    await sp.setBool('isLoggedIn', false);
    await sp.remove('loginType');

    // recomendado: limpar versão ao sair
    await AppVersionService.clearSelectedVersion();

    // volta pro Gate pelo ROOT navigator
    await AppNavigator.goToGateClearingStack();
  }

  String _iniciaisFromText(String text) {
    final t = text.trim();
    if (t.isEmpty) return '';
    final partes =
        t.split(RegExp(r'\s+')).where((p) => p.trim().isNotEmpty).toList();
    if (partes.isEmpty) return '';
    if (partes.length == 1) return partes.first.characters.first.toUpperCase();
    return '${partes.first.characters.first.toUpperCase()}${partes.last.characters.first.toUpperCase()}';
  }

  /// A pílula de seleção do M3: raio 28, recuada 12dp das bordas do drawer.
  ///
  /// Antes a seleção era um retângulo que sangrava até a borda direita, o que
  /// é Material 2. O recuo é o que faz a pílula ler como "este item", e não
  /// "esta faixa da tela".
  static const EdgeInsets _recuoPilula = EdgeInsets.symmetric(horizontal: 12);
  static const ShapeBorder _pilula = StadiumBorder();

  Widget _treeGroup({
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: _recuoPilula,
      child: ExpansionTile(
        leading: Icon(icon, color: cs.onSurfaceVariant),
        title: Text(title, style: tt.labelLarge),
        // Sem as bordas padrão do ExpansionTile: eram duas linhas full-width
        // em volta de cada grupo aberto, puro ruído de Material 2. Quem separa
        // os grupos agora é o espaço.
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.only(left: 16),
        iconColor: cs.onSurfaceVariant,
        collapsedIconColor: cs.onSurfaceVariant,
        children: children,
      ),
    );
  }

  Widget _subItem({
    required IconData icon,
    required String title,
    required String route,
  }) {
    // `widget.currentRoute`, e não o `ModalRoute`: toda tela já passa a
    // própria rota ao construir o drawer, e no primeiro boot o `ModalRoute`
    // ainda é `/gate` — então nada aparecia marcado até o usuário navegar
    // pelo menos uma vez. O parâmetro já existia e estava sem uso.
    final selected = widget.currentRoute == route;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final cor = selected ? cs.onSecondaryContainer : cs.onSurfaceVariant;

    return ListTile(
      shape: _pilula,
      visualDensity: VisualDensity.compact,
      minLeadingWidth: 24,
      leading: Icon(icon, size: 20, color: cor),
      title: Text(title, style: tt.bodyMedium?.copyWith(color: cor)),
      selected: selected,
      selectedTileColor: cs.secondaryContainer,
      onTap: () => _go(route),
    );
  }

  Widget _menuItem({
    required IconData icon,
    required String label,
    required String route,
  }) {
    // Ver a nota em `_subItem`: a seleção vem de `widget.currentRoute`.
    final selected = widget.currentRoute == route;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final cor = selected ? cs.onSecondaryContainer : cs.onSurfaceVariant;

    return Padding(
      padding: _recuoPilula,
      child: ListTile(
        shape: _pilula,
        visualDensity: VisualDensity.compact,
        leading: Icon(icon, color: cor),
        title: Text(label, style: tt.labelLarge?.copyWith(color: cor)),
        selected: selected,
        selectedTileColor: cs.secondaryContainer,
        onTap: () => _go(route),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    String nome = 'Bem-vindo';
    String email = 'Faça login';
    String iniciais = '';

    if (_loadingUser) {
      nome = 'Carregando...';
      email = '';
    } else if (_usuarioFirebase != null) {
      nome =
          (_usuarioFirebase!.displayName?.trim().isNotEmpty == true)
              ? _usuarioFirebase!.displayName!.trim()
              : 'Usuário Google';
      email = _usuarioFirebase!.email ?? '';
      iniciais = _iniciaisFromText(nome.isNotEmpty ? nome : email);
    } else if (_usuarioLocal != null) {
      nome =
          (_usuarioLocal!.nome != null && _usuarioLocal!.nome.trim().isNotEmpty)
              ? _usuarioLocal!.nome.trim()
              : 'Usuário local';
      email = _usuarioLocal!.email;
      iniciais = _iniciaisFromText(nome.isNotEmpty ? nome : email);
    }

    return Drawer(
      child: SafeArea(
        // Column + Expanded, e não uma ListView só: o "Sair" ficava no fim da
        // lista rolável e, com ~30 rotas acima dele, nunca aparecia sem rolar
        // até o fim — no print ele estava literalmente cortado pela borda da
        // tela. Agora é rodapé fixo.
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 8),
          children: [
            // Era um `DrawerHeader`, que tem altura fixa de 160dp e encosta o
            // conteúdo embaixo — daí a faixa de verde vazia acima do avatar.
            // Aqui a altura é a do conteúdo, e o cabeçalho fica na cor da
            // superfície: no M3 a cor cheia é da ação, não do topo.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: cs.primaryContainer,
                    child: iniciais.isEmpty
                        ? Icon(Icons.person_outline,
                            color: cs.onPrimaryContainer, size: 24)
                        : Text(
                            iniciais,
                            style: tt.titleMedium
                                ?.copyWith(color: cs.onPrimaryContainer),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nome,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.titleSmall,
                        ),
                        Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            _menuItem(icon: Icons.home_outlined, label: 'Home', route: '/'),
            _treeGroup(
              icon: Icons.badge_outlined,
              title: 'Cadastro',
              children: [
                _subItem(
                  icon: Icons.account_balance_outlined,
                  title: 'Contas bancárias',
                  route: '/contas-bancarias',
                ),
                _subItem(
                  icon: Icons.credit_card_outlined,
                  title: 'Cartão',
                  route: '/cartoes-credito',
                ),
                _subItem(
                  icon: Icons.savings_outlined,
                  title: 'Minha renda',
                  route: '/minha-renda',
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.category, size: 20),
                  title: const Text('Minhas categorias'),
                  onTap: () {
                    if (Navigator.canPop(context)) Navigator.pop(context);
                    Navigator.pushNamed(
                      context,
                      CategoriasPersonalizadasPage.routeName,
                    );
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.account_tree_outlined, size: 20),
                  title: const Text('Subcategorias'),
                  onTap: () {
                    if (Navigator.canPop(context)) Navigator.pop(context);
                    Navigator.pushNamed(
                      context,
                      SubcategoriasPersonalizadasPage.routeName,
                    );
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.insights_outlined, size: 20),
                  title: const Text('Métricas (limites)'),
                  onTap: () {
                    if (Navigator.canPop(context)) Navigator.pop(context);
                    Navigator.pushNamed(context, MetricasPage.routeName);
                  },
                ),
              ],
            ),
            _treeGroup(
              icon: Icons.swap_vert_circle_outlined,
              title: 'Movimentação',
              children: [
                _subItem(
                  icon: Icons.table_rows_outlined,
                  title: 'Lançamentos',
                  route: '/lancamentos',
                ),
                _subItem(
                  icon: Icons.view_timeline_outlined,
                  title: 'Parcelamentos',
                  route: ParcelamentosPage.routeName,
                ),
                _subItem(
                  icon: Icons.receipt_long_outlined,
                  title: 'Fatura do cartão de crédito',
                  route: FaturasSalvasPage.routeName,
                ),
                _subItem(
                  icon: Icons.home_work_outlined,
                  title: 'Despesas fixas',
                  route: '/despesas-fixas',
                ),
                _subItem(
                  icon: Icons.request_quote_outlined,
                  title: 'Contas a pagar',
                  route: '/contas-pagar',
                ),
                _subItem(
                  icon: Icons.upload_file_outlined,
                  title: 'Importar extrato (OFX/CSV)',
                  route: ImportarExtratoPage.routeName,
                ),
              ],
            ),
            _treeGroup(
              icon: Icons.build_outlined,
              title: 'Manutenção',
              children: [
                _subItem(
                  icon: Icons.local_offer_outlined,
                  title: 'Monitoramento de preços',
                  route: MonitoramentoPrecosPage.routeName,
                ),
                _subItem(
                  icon: Icons.table_restaurant_outlined,
                  title: 'Mesas (conta do bar)',
                  route: MesasPage.routeName,
                ),
                _subItem(
                  icon: Icons.storefront_outlined,
                  title: 'Locais e cardápios',
                  route: EstabelecimentosPage.routeName,
                ),
                _subItem(
                  icon: Icons.event_note_outlined,
                  title: 'Planejar gastos (viagem/evento)',
                  route: PlanejamentosDespesaListPage.routeName,
                ),
                _subItem(
                  icon: Icons.people_outline,
                  title: 'Pessoas que me devem',
                  route: PessoasMeDevemPage.routeName,
                ),
              ],
            ),
            _treeGroup(
              icon: Icons.trending_up,
              title: 'Investimento',
              children: [
                _subItem(
                  icon: Icons.account_balance_wallet_outlined,
                  title: 'Carteiras',
                  route: '/investimentos/carteiras',
                ),
              ],
            ),
            _treeGroup(
              icon: Icons.assessment_outlined,
              title: 'Resumo e comparativos',
              children: [
                _subItem(
                  icon: Icons.calendar_month_outlined,
                  title: 'Resumo (Mensal/Semanal)',
                  route: '/graficos',
                ),
                _subItem(
                  icon: Icons.insights_outlined,
                  title: 'Análises de métricas',
                  route: MetricasAnalisesPage.routeName,
                ),
                _subItem(
                  icon: Icons.compare_arrows,
                  title: 'Comparativo de meses',
                  route: '/comparativo-mes',
                ),
                _subItem(
                  icon: Icons.swap_vert,
                  title: 'Comparativo (Ganhos x Gastos)',
                  route: ComparativoGanhosGastosPage.routeName,
                ),
                _subItem(
                  icon: Icons.trending_up,
                  title: 'Previsão de fluxo',
                  route: PrevisaoFluxoCaixaPage.routeName,
                ),
              ],
            ),
            _treeGroup(
              icon: Icons.integration_instructions_outlined,
              title: 'Integração',
              children: [
                _subItem(
                  icon: Icons.link,
                  title: 'Associação',
                  route: AssociacaoPage.routeName,
                ),
                _subItem(
                  icon: Icons.cloud_sync_outlined,
                  title: 'Faturas de cartão',
                  route: FaturasCartaoPage.routeName,
                ),
                _subItem(
                  icon: Icons.backup_outlined,
                  title: 'Backup na nuvem',
                  route: BackupRestoreCloudPage.routeName,
                ),
              ],
            ),
            _treeGroup(
              icon: Icons.settings_outlined,
              title: 'Configuração',
              children: [
                _subItem(
                  icon: Icons.color_lens_outlined,
                  title: 'Tema do aplicativo',
                  route: ConfigTemaPage.routeName,
                ),
                _subItem(
                  icon: Icons.tune_outlined,
                  title: 'Parâmetros',
                  route: ParametrosPage.routeName,
                ),
                _subItem(
                  icon: Icons.auto_awesome_outlined,
                  title: 'FinTrack IA',
                  route: IaChatPage.routeName,
                ),
                _subItem(
                  icon: Icons.history_toggle_off,
                  title: 'Limpar histórico',
                  route: '/limpar-historico',
                ),
              ],
            ),
            _menuItem(
              icon: Icons.info_outline,
              label: 'Sobre',
              route: SobrePage.routeName,
            ),

            // Aparece quando há URL: a do build ou a salva em Parâmetros.
            if (Sync.configurado)
              ListTile(
                leading: Icon(Icons.sync, color: cs.primary),
                title: const Text('Sincronizar agora'),
                subtitle: Text(
                  Sync.urlApi,
                  style: TextStyle(
                    fontSize: 11,
                    color: cs.onBackground.withOpacity(0.6),
                  ),
                ),
                onTap: _sincronizar,
              )
            // Sem URL o app não fala com a API nenhuma vez, e antes disto o
            // menu simplesmente não mostrava nada -- o aparelho ficava fora
            // do sync sem nada na tela dizendo isso. Daqui já dá para ir
            // configurar.
            else
              ListTile(
                leading: Icon(Icons.sync_disabled, color: cs.onSurfaceVariant),
                title: const Text('Sincronização desligada'),
                subtitle: Text(
                  'Informe a URL em Parâmetros para ver aqui o que você '
                  'lançou nos outros aparelhos',
                  style: TextStyle(
                    fontSize: 11,
                    color: cs.onBackground.withOpacity(0.6),
                  ),
                ),
                onTap: () => _go(ParametrosPage.routeName),
              ),

                ],
              ),
            ),
            Divider(height: 1, color: cs.outlineVariant),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: ListTile(
                shape: _pilula,
                visualDensity: VisualDensity.compact,
                leading: Icon(Icons.logout, color: cs.error),
                title: Text(
                  'Sair',
                  style: tt.labelLarge?.copyWith(color: cs.error),
                ),
                onTap: _logout,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
