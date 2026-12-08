import '../../infrastructure/services/zerar_banca_service.dart';

/// Usecase para zerar o saldo bancário
class ZerarBancaUseCase {
  final ZerarBancaService _zerarBancaService;

  ZerarBancaUseCase(this._zerarBancaService);

  /// Executa a operação de zeramento de banca
  /// 
  /// [dataInicio] - Data a partir da qual manter os débitos parcelados (yyyy-MM-dd)
  /// Se não fornecida, usa a data atual
  Future<ZerarBancaResult> execute({String? dataInicio}) async {
    return _zerarBancaService.zerarBanca(dataInicio: dataInicio);
  }
}
