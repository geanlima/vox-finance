import 'package:flutter/material.dart';
import 'package:vox_finance/ui/pages/home/home_blocos.dart';

/// Escolhe quais blocos aparecem na Home.
///
/// Devolve `true` ao fechar se alguma coisa mudou, para a Home se recarregar
/// sem precisar de um refresh manual.
class HomeConfigPage extends StatefulWidget {
  const HomeConfigPage({super.key});

  static const routeName = '/configuracao-home';

  @override
  State<HomeConfigPage> createState() => _HomeConfigPageState();
}

class _HomeConfigPageState extends State<HomeConfigPage> {
  Set<BlocoHome> _visiveis = const {};
  bool _carregando = true;
  bool _mudou = false;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final visiveis = await PreferenciasHome.carregar();
    if (!mounted) return;
    setState(() {
      _visiveis = visiveis;
      _carregando = false;
    });
  }

  Future<void> _alternar(BlocoHome bloco, bool visivel) async {
    // Grava antes de redesenhar: se a gravação falhar, o switch não fica
    // mostrando um estado que o disco não tem.
    await PreferenciasHome.definir(bloco, visivel);
    if (!mounted) return;
    setState(() {
      _visiveis = {
        for (final b in BlocoHome.values)
          if (b == bloco ? visivel : _visiveis.contains(b)) b,
      };
      _mudou = true;
    });
  }

  Future<void> _mostrarTodos() async {
    await PreferenciasHome.mostrarTodos();
    if (!mounted) return;
    setState(() {
      _visiveis = BlocoHome.values.toSet();
      _mudou = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final total = BlocoHome.values.length;
    final ativos = _visiveis.length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (jaSaiu, _) {
        if (jaSaiu) return;
        Navigator.pop(context, _mudou);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Personalizar a Home'),
          actions: [
            if (ativos < total)
              TextButton(
                onPressed: _mostrarTodos,
                child: const Text('Mostrar todos'),
              ),
          ],
        ),
        body: _carregando
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Text(
                      ativos == 0
                          ? 'Nenhum bloco visível. A Home vai ficar vazia.'
                          : '$ativos de $total blocos aparecem na Home. '
                              'Um bloco escondido não é calculado, então a '
                              'Home também abre mais rápido.',
                      style: TextStyle(
                        color: ativos == 0 ? cs.error : cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  for (final bloco in BlocoHome.values)
                    SwitchListTile(
                      value: _visiveis.contains(bloco),
                      onChanged: (v) => _alternar(bloco, v),
                      secondary: Icon(
                        bloco.icone,
                        color: _visiveis.contains(bloco)
                            ? cs.primary
                            : cs.onSurfaceVariant,
                      ),
                      title: Text(
                        bloco.titulo,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(bloco.descricao),
                      isThreeLine: bloco.descricao.length > 60,
                    ),
                ],
              ),
      ),
    );
  }
}
