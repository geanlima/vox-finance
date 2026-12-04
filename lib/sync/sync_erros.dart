/// Tudo o que pode dar errado numa rodada de sync, num lugar so.
///
/// Fica separado do transporte porque nem toda falha vem da rede: "outra
/// pessoa logou neste aparelho" e uma decisao de dominio, nao um HTTP.
///
/// O tipo e fechado (`sealed`) para que acrescentar uma falha nova obrigue a
/// revisar quem trata falha -- num app de financas, o jeito errado de lidar
/// com erro de sync e tratar tudo como "tente de novo".
library;

sealed class SyncErro implements Exception {
  final String mensagem;
  const SyncErro(this.mensagem);

  @override
  String toString() => 'SyncErro: $mensagem';
}

/// Ninguem logado, ou o token foi recusado mesmo depois de renovado.
///
/// O motor para em silencio: nao ha o que tentar de novo sem o usuario entrar
/// na conta.
class SyncSemSessao extends SyncErro {
  const SyncSemSessao([super.mensagem = 'sem sessao valida']);
}

/// A API respondeu, mas com erro.
class SyncErroHttp extends SyncErro {
  final int status;
  final String corpo;

  SyncErroHttp(this.status, this.corpo)
      : super('HTTP $status: '
            '${corpo.length > 300 ? corpo.substring(0, 300) : corpo}');
}

/// Nao deu para falar com a API (sem rede, servidor fora, timeout).
///
/// Separado de [SyncErroHttp] porque e o caso normal de um app offline-first:
/// nao e erro, e so "mais tarde".
class SyncSemRede extends SyncErro {
  const SyncSemRede([super.mensagem = 'API inalcancavel']);
}

/// Outra pessoa logou neste aparelho sem o banco ter sido limpo.
///
/// O sync para em vez de continuar: as linhas daqui pertencem a conta
/// anterior, e subir elas sob o novo `uid` entregaria os dados de um usuario
/// para o outro.
class SyncDonoDiferente extends SyncErro {
  final String donoDoBanco;
  final String donoLogado;

  SyncDonoDiferente(this.donoDoBanco, this.donoLogado)
      : super('o banco local pertence a outra conta ($donoDoBanco), e quem '
            'esta logado e $donoLogado');
}
