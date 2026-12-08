/// EXEMPLO PRÁTICO: Como integrar a função Zerar Banca no seu projeto
/// 
/// Este arquivo mostra exemplos de uso em diferentes cenários
library;

import 'package:sqflite/sqflite.dart';
import 'infrastructure/services/zerar_banca_service.dart';
import 'application/usecases/zerar_banca_usecase.dart';

/// ============================================================================
/// EXEMPLO 1: Integração simples em um controlador/serviço
/// ============================================================================
class FinanceController {
  final Database db;

  FinanceController(this.db);

  /// Método para zerar banca
  Future<void> zerarMinhasBanca() async {
    final service = ZerarBancaService(db);
    
    try {
      final resultado = await service.zerarBanca(
        dataInicio: DateTime.now().toIso8601String().split('T')[0],
      );
      
      print('✅ ${resultado.mensagem}');
    } catch (e) {
      print('❌ Erro: $e');
      rethrow;
    }
  }
}

/// ============================================================================
/// EXEMPLO 2: Com UI e confirmação do usuário
/// ============================================================================
class ZerarBancaDialogService {
  final Database db;

  ZerarBancaDialogService(this.db);

  /// Executa zerar banca com confirmação
  Future<bool> executarComConfirmacao({
    required String dataEscolhida,
  }) async {
    final service = ZerarBancaService(db);
    
    try {
      final resultado = await service.zerarBanca(
        dataInicio: dataEscolhida,
      );
      
      // Aqui você poderia mostrar um dialog com o resultado
      print('Operação concluída:');
      print('- Movimentos deletados: ${resultado.movimentosDeletados}');
      print('- Parcelamentos mantidos: ${resultado.parcelamentosMantidos}');
      print('- Débitos removidos: ${resultado.parcelamentosRemovidos}');
      
      return true;
    } catch (e) {
      print('Erro ao zerar banca: $e');
      return false;
    }
  }
}

/// ============================================================================
/// EXEMPLO 3: Com UseCase (Clean Architecture)
/// ============================================================================
class MinhaPage {
  final Database db;

  MinhaPage(this.db);

  Future<void> onZerarBancaBtnPressed() async {
    // Instanciar serviço e usecase
    final service = ZerarBancaService(db);
    final usecase = ZerarBancaUseCase(service);
    
    // Executar
    final resultado = await usecase.execute(
      dataInicio: '2024-12-01',
    );
    
    // Usar o resultado
    _mostrarResultado(resultado);
  }
  
  void _mostrarResultado(ZerarBancaResult resultado) {
    // Sua lógica de UI aqui
  }
}

/// ============================================================================
/// EXEMPLO 4: Zerar com data dinâmica
/// ============================================================================
class ZerarBancaComDatePicker {
  final Database db;

  ZerarBancaComDatePicker(this.db);

  /// Zera banca com base em uma data escolhida pelo usuário
  Future<ZerarBancaResult> zerarComDataEscolhida(DateTime dataEscolhida) async {
    final service = ZerarBancaService(db);
    
    // Converter DateTime para string ISO
    final dataIso = dataEscolhida.toIso8601String().split('T')[0];
    
    return service.zerarBanca(dataInicio: dataIso);
  }
  
  /// Zera banca hoje
  Future<ZerarBancaResult> zerarHoje() async {
    final service = ZerarBancaService(db);
    return service.zerarBanca(); // Sem dataInicio usa hoje
  }
  
  /// Zera banca em uma data específica (ex: primeiro do mês)
  Future<ZerarBancaResult> zerarPrimeiroMesDoPeriodo(int ano, int mes) async {
    final service = ZerarBancaService(db);
    
    // Formatar como yyyy-MM-01
    final dataIso = '$ano-${mes.toString().padLeft(2, '0')}-01';
    
    return service.zerarBanca(dataInicio: dataIso);
  }
}

/// ============================================================================
/// EXEMPLO 5: Com tratamento de erro e logs
/// ============================================================================
class ZerarBancaComLogs {
  final Database db;
  final List<String> logs = [];

  ZerarBancaComLogs(this.db);

  Future<ZerarBancaResult?> executarComLogs(String dataInicio) async {
    _addLog('Iniciando operação de zeramento de banca...');
    _addLog('Data de referência: $dataInicio');
    
    final service = ZerarBancaService(db);
    
    try {
      _addLog('Executando operação...');
      
      final resultado = await service.zerarBanca(
        dataInicio: dataInicio,
      );
      
      _addLog('✅ Operação concluída com sucesso!');
      _addLog('Movimentos deletados: ${resultado.movimentosDeletados}');
      _addLog('Parcelamentos mantidos: ${resultado.parcelamentosMantidos}');
      _addLog('Débitos removidos: ${resultado.parcelamentosRemovidos}');
      
      return resultado;
    } catch (e) {
      _addLog('❌ Erro: $e');
      return null;
    }
  }
  
  void _addLog(String mensagem) {
    final timestamp = DateTime.now().toIso8601String();
    logs.add('[$timestamp] $mensagem');
    print(logs.last);
  }
  
  /// Exportar logs
  String exportarLogs() => logs.join('\n');
}

/// ============================================================================
/// EXEMPLO 6: Com backup automático
/// ============================================================================
class ZerarBancaComBackup {
  final Database db;

  ZerarBancaComBackup(this.db);

  /// Zera banca com backup automático
  Future<ZerarBancaResult> zerarComBackup(String dataInicio) async {
    try {
      // 1. Fazer backup (aqui você implementaria a lógica)
      await _fazerBackup();
      
      // 2. Executar zeramento
      final service = ZerarBancaService(db);
      final resultado = await service.zerarBanca(dataInicio: dataInicio);
      
      print('✅ Banca zerada com sucesso!');
      return resultado;
    } catch (e) {
      print('❌ Erro: $e');
      print('💾 Restaurando backup...');
      await _restaurarBackup();
      rethrow;
    }
  }
  
  Future<void> _fazerBackup() async {
    // Implementar backup aqui
    print('💾 Fazendo backup do banco de dados...');
    await Future.delayed(Duration(milliseconds: 100));
  }
  
  Future<void> _restaurarBackup() async {
    // Implementar restore aqui
    print('💾 Restaurando backup...');
    await Future.delayed(Duration(milliseconds: 100));
  }
}

/// ============================================================================
/// EXEMPLO 7: Usando em um Stream (para acompanhamento em tempo real)
/// ============================================================================
class ZerarBancaStream {
  final Database db;

  ZerarBancaStream(this.db);

  /// Executa zeramento e retorna um stream com atualizações
  Stream<ZerarBancaResult> executarComStream(String dataInicio) async* {
    try {
      yield* _zerarBancaComAtualizacoes(dataInicio);
    } catch (e) {
      print('Erro: $e');
      rethrow;
    }
  }
  
  Stream<ZerarBancaResult> _zerarBancaComAtualizacoes(
    String dataInicio,
  ) async* {
    final service = ZerarBancaService(db);
    final resultado = await service.zerarBanca(dataInicio: dataInicio);
    
    yield resultado;
  }
}

/// ============================================================================
/// EXEMPLO 8: Em um Bloc/Provider
/// ============================================================================
class ZerarBancaState {
  final bool carregando;
  final ZerarBancaResult? resultado;
  final String? erro;

  ZerarBancaState({
    this.carregando = false,
    this.resultado,
    this.erro,
  });
  
  factory ZerarBancaState.inicial() => ZerarBancaState();
  
  factory ZerarBancaState.carregando() => ZerarBancaState(carregando: true);
  
  factory ZerarBancaState.sucesso(ZerarBancaResult resultado) =>
      ZerarBancaState(resultado: resultado);
  
  factory ZerarBancaState.erro(String erro) => ZerarBancaState(erro: erro);
}

class ZerarBancaBloc {
  final Database db;
  ZerarBancaState _state = ZerarBancaState.inicial();
  
  ZerarBancaState get state => _state;

  ZerarBancaBloc(this.db);

  Future<void> executar(String dataInicio) async {
    _state = ZerarBancaState.carregando();
    
    try {
      final service = ZerarBancaService(db);
      final resultado = await service.zerarBanca(dataInicio: dataInicio);
      
      _state = ZerarBancaState.sucesso(resultado);
    } catch (e) {
      _state = ZerarBancaState.erro(e.toString());
    }
  }
}

/// ============================================================================
/// EXEMPLO 9: Validações antes de executar
/// ============================================================================
class ZerarBancaComValidacoes {
  final Database db;

  ZerarBancaComValidacoes(this.db);

  Future<ZerarBancaResult?> executarComValidacoes(String dataInicio) async {
    // Validação 1: Data válida
    if (!_isDataValida(dataInicio)) {
      print('❌ Data inválida: $dataInicio');
      return null;
    }
    
    // Validação 2: Data não é no futuro
    if (_isNoFuturo(dataInicio)) {
      print('❌ Data não pode ser no futuro');
      return null;
    }
    
    // Validação 3: Verificar se há dados antes dessa data
    final temDadosAntigos = await _verificarDadosAntigos(dataInicio);
    if (!temDadosAntigos) {
      print('⚠️ Nenhum dado anterior a $dataInicio para remover');
    }
    
    // Executar
    final service = ZerarBancaService(db);
    return service.zerarBanca(dataInicio: dataInicio);
  }
  
  bool _isDataValida(String dataIso) {
    try {
      DateTime.parse(dataIso);
      return true;
    } catch (e) {
      return false;
    }
  }
  
  bool _isNoFuturo(String dataIso) {
    final data = DateTime.parse(dataIso);
    return data.isAfter(DateTime.now());
  }
  
  Future<bool> _verificarDadosAntigos(String dataInicio) async {
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM movimentos WHERE data < ?',
      [dataInicio],
    );
    
    final count = (result.first['count'] as int?) ?? 0;
    return count > 0;
  }
}

/// ============================================================================
/// EXEMPLO 10: Executar periodicamente
/// ============================================================================
class ZerarBancaAutomatico {
  final Database db;

  ZerarBancaAutomatico(this.db);

  /// Zera banca no primeiro dia de cada mês
  Future<void> zerarNoPrimeiroDiaDoMes() async {
    final agora = DateTime.now();
    final proximoMes = DateTime(agora.year, agora.month + 1, 1);
    
    // Calcular tempo até o próximo mês
    final diferenca = proximoMes.difference(agora);
    
    // Aguardar até o primeiro dia do próximo mês
    await Future.delayed(diferenca);
    
    // Zerar banca
    final service = ZerarBancaService(db);
    final resultado = await service.zerarBanca(
      dataInicio: proximoMes.toIso8601String().split('T')[0],
    );
    
    print('✅ Banca zerada automaticamente: ${resultado.mensagem}');
  }
}

// ============================================================================
// Mais exemplos podem ser adicionados conforme necessário
// ============================================================================
