import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/ui/core/enum/categoria.dart';
import 'package:vox_finance/ui/core/enum/forma_pagamento.dart';
import 'package:vox_finance/ui/data/models/categoria_personalizada.dart';
import 'package:vox_finance/ui/data/models/lancamento.dart';
import 'package:vox_finance/ui/pages/home/widgets/resumo_mes_card.dart';

Lancamento _lanc({
  required double valor,
  bool pago = true,
  bool pagamentoFatura = false,
  Categoria categoria = Categoria.outros,
  int? idCategoriaPersonalizada,
  int? parcelaTotal,
  String? grupoParcelas,
}) {
  return Lancamento(
    valor: valor,
    descricao: 'teste',
    formaPagamento: FormaPagamento.dinheiro,
    dataHora: DateTime(2026, 12, 3, 12),
    pago: pago,
    pagamentoFatura: pagamentoFatura,
    categoria: categoria,
    idCategoriaPersonalizada: idCategoriaPersonalizada,
    parcelaTotal: parcelaTotal,
    grupoParcelas: grupoParcelas,
  );
}

void main() {
  group('gastos do mes na Home', () {
    test('so entra o que esta pago', () {
      final r = agruparResumoMes(
        [
          _lanc(valor: 100),
          _lanc(valor: 50, pago: false),
        ],
        const {},
      );

      expect(r.despesas, 100);
    });

    test('pagamento de fatura fica de fora, para nao contar o gasto 2x', () {
      final r = agruparResumoMes(
        [
          _lanc(valor: 80),
          _lanc(valor: 500, pagamentoFatura: true),
        ],
        const {},
      );

      expect(r.despesas, 80);
      expect(r.fatias.length, 1);
    });

    test('agrupa por categoria e ordena da maior para a menor', () {
      final r = agruparResumoMes(
        [
          _lanc(valor: 10, categoria: Categoria.transporte),
          _lanc(valor: 70, categoria: Categoria.alimentacao),
          _lanc(valor: 30, categoria: Categoria.alimentacao),
        ],
        const {},
      );

      expect(
        r.fatias.map((f) => f.label).toList(),
        ['Alimentação', 'Transporte'],
      );
      expect(r.fatias.first.total, 100);
    });

    test('o percentual de cada fatia fecha em 100', () {
      final r = agruparResumoMes(
        [
          _lanc(valor: 75, categoria: Categoria.alimentacao),
          _lanc(valor: 25, categoria: Categoria.transporte),
        ],
        const {},
      );

      expect(r.percentual(r.fatias[0]), 75);
      expect(r.percentual(r.fatias[1]), 25);
      expect(
        r.fatias.fold<double>(0, (a, f) => a + r.percentual(f)),
        closeTo(100, 0.001),
      );
    });

    test('categoria personalizada manda no nome e na cor', () {
      final cat = CategoriaPersonalizada(
        id: 7,
        nome: 'Pet',
        tipoMovimento: TipoMovimento.despesa,
        corHex: '#FF112233',
      );

      final r = agruparResumoMes(
        [_lanc(valor: 25, idCategoriaPersonalizada: 7)],
        {7: cat},
      );

      expect(r.fatias.single.label, 'Pet');
      expect(r.fatias.single.cor, const Color(0xFF112233));
    });

    test('acima de 6 categorias o resto vira Outros, sem perder valor', () {
      final despesas = [
        for (var i = 0; i < 9; i++)
          _lanc(valor: (9 - i) * 10, idCategoriaPersonalizada: i),
      ];
      final cats = {
        for (var i = 0; i < 9; i++)
          i: CategoriaPersonalizada(
            id: i,
            nome: 'Cat $i',
            tipoMovimento: TipoMovimento.despesa,
          ),
      };

      final r = agruparResumoMes(despesas, cats);

      expect(r.fatias.length, 6);
      expect(r.fatias.last.label, kLabelDemais);
      // Nao pode colidir com a categoria "Outros" do enum: as duas na mesma
      // legenda nao tinham como ser distinguidas.
      expect(r.fatias.last.label, isNot('Outros'));
      expect(r.despesas, 450);
      expect(r.fatias.fold<double>(0, (a, f) => a + f.total), 450);
    });

    test('separa parcela de lancamento avulso, e as duas somam o total', () {
      final r = agruparResumoMes(
        [
          _lanc(valor: 300, parcelaTotal: 6, grupoParcelas: 'g1'),
          _lanc(valor: 200, parcelaTotal: 3, grupoParcelas: 'g2'),
          _lanc(valor: 150),
        ],
        const {},
      );

      expect(r.parcelas, 500);
      expect(r.avulsos, 150);
      expect(r.despesas, 650);
      expect(r.parcelas + r.avulsos, r.despesas);
    });

    test('parcela unica e lancamento avulso, nao parcelamento', () {
      expect(ehParcela(_lanc(valor: 10, parcelaTotal: 1)), isFalse);
      expect(ehParcela(_lanc(valor: 10)), isFalse);
      expect(ehParcela(_lanc(valor: 10, parcelaTotal: 2)), isTrue);
    });

    test('linha antiga com grupo e sem total ainda conta como parcela', () {
      expect(ehParcela(_lanc(valor: 10, grupoParcelas: 'g9')), isTrue);
      expect(ehParcela(_lanc(valor: 10, grupoParcelas: '  ')), isFalse);
    });

    test('o que nao esta pago fica de fora dos dois indicadores', () {
      final r = agruparResumoMes(
        [
          _lanc(valor: 400, pago: false, parcelaTotal: 4, grupoParcelas: 'g1'),
          _lanc(valor: 90, pago: false),
          _lanc(valor: 60),
        ],
        const {},
      );

      expect(r.parcelas, 0);
      expect(r.avulsos, 60);
      expect(r.despesas, 60);
    });

    test('mes sem nada pago nao tem despesa', () {
      final r = agruparResumoMes([_lanc(valor: 10, pago: false)], const {});

      expect(r.semDespesas, isTrue);
      expect(r.fatias, isEmpty);
      expect(r.parcelas, 0);
      expect(r.avulsos, 0);
    });
  });
}
