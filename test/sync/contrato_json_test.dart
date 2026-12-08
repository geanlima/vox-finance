import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vox_finance/sync/sync_contratos.dart';

/// O JSON que atravessa a rede, fixado como texto literal.
///
/// Este arquivo tem um par do outro lado:
/// `api/VoxFinance.Api.Tests/ContratoJsonTests.cs`, que pega **estes mesmos
/// literais** e confere que o C# os entende.
///
/// Por que amarrar assim: um nome de campo divergente nao da erro em lugar
/// nenhum. `dados` chega nulo, a linha e gravada vazia, e o usuario descobre
/// que o lancamento perdeu o valor olhando o extrato semanas depois. Nenhum
/// teste de unidade de um lado so pega isso.
void main() {
  /// Exatamente o que `SyncApiHttp.enviar` poe no corpo do POST.
  const corpoEnvio = '{"aparelho":"ap-1","mudancas":['
      '{"tabela":"lancamentos",'
      '"syncId":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",'
      '"versao":1700000000123,'
      '"excluido":false,'
      '"dados":{"valor":50.5,"descricao":"Mercado",'
      '"id_conta":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","id_cartao":null}}]}';

  /// Exatamente o que a API devolve em `GET /sync/receber`.
  const respostaRecebimento = '{"mudancas":['
      '{"tabela":"conta_bancaria",'
      '"syncId":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",'
      '"versao":1700000000000,'
      '"excluido":false,'
      '"dados":{"descricao":"Itau","ativa":1}}],'
      '"cursor":42,"temMais":true}';

  test('o corpo do envio sai no formato que a API espera', () {
    final mudanca = Mudanca(
      tabela: 'lancamentos',
      syncId: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
      versao: 1700000000123,
      dados: const {
        'valor': 50.5,
        'descricao': 'Mercado',
        'id_conta': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'id_cartao': null,
      },
    );

    final corpo = jsonEncode({
      'aparelho': 'ap-1',
      'mudancas': [mudanca.paraJson()],
    });

    expect(corpo, corpoEnvio);
  });

  test('a resposta do recebimento e lida campo a campo', () {
    final r = ReceberResposta.doJson(
      (jsonDecode(respostaRecebimento) as Map).cast<String, Object?>(),
    );

    expect(r.cursor, 42);
    expect(r.temMais, isTrue);
    expect(r.mudancas, hasLength(1));

    final m = r.mudancas.single;
    expect(m.tabela, 'conta_bancaria');
    expect(m.syncId, 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
    expect(m.versao, 1700000000000);
    expect(m.excluido, isFalse);
    expect(m.dados['descricao'], 'Itau');
    expect(m.dados['ativa'], 1);
  });

  test('lapide viaja sem dados e volta com mapa vazio', () {
    final m = Mudanca(
      tabela: 'conta_bancaria',
      syncId: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
      versao: 1,
      excluido: true,
    );

    expect(
      jsonEncode(m.paraJson()),
      '{"tabela":"conta_bancaria",'
      '"syncId":"cccccccc-cccc-4ccc-8ccc-cccccccccccc",'
      '"versao":1,"excluido":true,"dados":{}}',
    );

    // A API guarda `{}` para lapide; ler como mapa vazio e nao como null evita
    // um null check em cada uso de `dados`.
    final volta = Mudanca.doJson(
      (jsonDecode(jsonEncode(m.paraJson())) as Map).cast<String, Object?>(),
    );
    expect(volta.dados, isEmpty);
    expect(volta.excluido, isTrue);
  });

  test('a resposta do envio traz o conflito com o conteudo do servidor', () {
    const corpo = '{"cursor":7,"aceitas":2,'
        '"recusadas":[{"tabela":"xpto","syncId":"nao-uuid",'
        '"motivo":"tabela fora da lista"}],'
        '"conflitos":[{"tabela":"conta_bancaria",'
        '"syncId":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",'
        '"versao":1700000009999,"excluido":false,'
        '"dados":{"descricao":"Nome do servidor"}}]}';

    final r = EnviarResposta.doJson(
      (jsonDecode(corpo) as Map).cast<String, Object?>(),
    );

    expect(r.cursor, 7);
    expect(r.aceitas, 2);
    expect(r.recusadas.single.motivo, 'tabela fora da lista');
    // E o conteudo do servidor que permite ao app se alinhar na mesma rodada.
    expect(r.conflitos.single.dados['descricao'], 'Nome do servidor');
  });
}
