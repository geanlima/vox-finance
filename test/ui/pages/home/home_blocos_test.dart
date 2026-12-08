import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vox_finance/ui/pages/home/home_blocos.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('sem nada gravado, todos os blocos aparecem', () async {
    expect(await PreferenciasHome.carregar(), BlocoHome.values.toSet());
  });

  test('esconder um bloco tira só ele', () async {
    await PreferenciasHome.definir(BlocoHome.lembretes, false);

    final visiveis = await PreferenciasHome.carregar();
    expect(visiveis.contains(BlocoHome.lembretes), isFalse);
    expect(visiveis.length, BlocoHome.values.length - 1);
  });

  test('mostrar de volta desfaz', () async {
    await PreferenciasHome.definir(BlocoHome.orcamento, false);
    await PreferenciasHome.definir(BlocoHome.orcamento, true);

    expect(await PreferenciasHome.carregar(), contains(BlocoHome.orcamento));
  });

  test('mostrarTodos limpa qualquer escolha anterior', () async {
    for (final b in BlocoHome.values) {
      await PreferenciasHome.definir(b, false);
    }
    expect(await PreferenciasHome.carregar(), isEmpty);

    await PreferenciasHome.mostrarTodos();
    expect(await PreferenciasHome.carregar(), BlocoHome.values.toSet());
  });

  test('um bloco novo nasce visível mesmo com escolhas já gravadas', () async {
    // Simula o disco de quem já personalizou a Home antes de o bloco existir:
    // só as chaves antigas estão gravadas. O bloco "novo" aqui é qualquer um
    // que não apareça nesse mapa -- ele tem de vir visível, e não sumir.
    final antigo = BlocoHome.values.first;
    final novo = BlocoHome.values.last;
    SharedPreferences.setMockInitialValues({
      'home_bloco_${antigo.chave}': false,
    });

    final visiveis = await PreferenciasHome.carregar();
    expect(visiveis.contains(antigo), isFalse);
    expect(visiveis.contains(novo), isTrue);
  });

  test('as chaves gravadas são estáveis e únicas', () async {
    // Se duas chaves colidirem, esconder um bloco esconde o outro junto.
    final chaves = BlocoHome.values.map((b) => b.chave).toList();
    expect(chaves.toSet().length, chaves.length);
    for (final c in chaves) {
      expect(c, isNotEmpty);
    }
  });
}
