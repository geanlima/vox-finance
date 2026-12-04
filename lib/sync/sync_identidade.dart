/// Quem e o dono dos dados, e com que credencial a API vai ser chamada.
///
/// Fica atras de uma interface por dois motivos. O primeiro e teste: o motor
/// de sync e testavel sem Firebase nenhum. O segundo e desenho -- o Firebase
/// esta no projeto **so** como provedor de login, e deixa-lo entrar na camada
/// de sync convidaria a usar o resto dele depois.
abstract interface class SyncIdentidade {
  /// O `uid` de quem esta logado, ou `null` se ninguem esta.
  ///
  /// E o valor que vai para `sync_usuario_id` em cada linha e o que a API usa
  /// como dono. Sem ele nao ha sync: so o aparelho sabe de quem e o dado.
  Future<String?> uid();

  /// O ID token para o cabecalho `Authorization`.
  ///
  /// [renovar] forca um token novo; o motor usa isso uma vez quando a API
  /// responde 401, para distinguir "token expirou" de "sessao caiu".
  Future<String?> token({bool renovar = false});
}

/// Identidade fixa, para teste e para rodar o sync em script.
class SyncIdentidadeFixa implements SyncIdentidade {
  final String? _uid;
  final String? _token;

  const SyncIdentidadeFixa({String? uid, String? token})
      : _uid = uid,
        _token = token;

  @override
  Future<String?> uid() async => _uid;

  @override
  Future<String?> token({bool renovar = false}) async => _token;
}
