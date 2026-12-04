# 🏦 Função Zerar Banca - Documentação

## 📋 O que faz?

A função **Zerar Banca** permite resetar seu saldo bancário **mantendo todos os débitos parcelados** (cartão parcelado, parcelamentos, etc) que começam a partir de uma data específica.

## 🎯 Objetivo

Começar um novo ciclo financeiro zerando o histórico anterior, mas preservando as obrigações futuras.

## 📁 Arquivos criados

```
lib/v2/
├── infrastructure/
│   └── services/
│       └── zerar_banca_service.dart      # Serviço principal da lógica
├── application/
│   └── usecases/
│       └── zerar_banca_usecase.dart      # Usecase (Clean Architecture)
└── presentation/
    └── pages/
        └── balanco/
            └── zerar_banca_page.dart     # Página da UI com exemplo
```

## 🚀 Como usar

### Opção 1: Usar via Usecase (Recomendado - Clean Architecture)

```dart
import 'package:sqflite/sqflite.dart';
import 'lib/v2/infrastructure/services/zerar_banca_service.dart';
import 'lib/v2/application/usecases/zerar_banca_usecase.dart';

// Obter database (você já tem isso em seu projeto)
final db = widget.dbService.getDatabase();

// Criar serviço e usecase
final service = ZerarBancaService(db);
final usecase = ZerarBancaUseCase(service);

// Executar
final resultado = await usecase.execute(
  dataInicio: '2024-12-01', // opcional, usa hoje se não informado
);

// Verificar resultado
print(resultado.mensagem);
// Output:
// Banca zerada com sucesso em 2024-12-01!
// - Movimentos deletados: 45
// - Parcelamentos mantidos: 12
// - Outros débitos cancelados: 3
```

### Opção 2: Usar o Serviço diretamente

```dart
import 'lib/v2/infrastructure/services/zerar_banca_service.dart';

final service = ZerarBancaService(db);

final resultado = await service.zerarBanca(
  dataInicio: '2024-12-01',
);
```

### Opção 3: Usar a Página de UI

A página `ZerarBancaPage` já contém uma interface completa com:
- Seleção de data via DatePicker
- Dialog de confirmação
- Exibição de resultado
- Tratamento de erros

```dart
// No seu drawer ou menu
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (_) => ZerarBancaPage(dbService: widget.dbService),
  ),
);
```

## 🔄 O que acontece em cada tabela

### ✅ Mantém (a partir da data):
- **Parcelamentos** com status `a_pagar` (cartão parcelado)
- **Despesas Fixas** com status `a_pagar`
- **Despesas Variáveis** com status `a_pagar`

### ❌ Remove/Cancela:
- **Movimentos** anteriores à data
- **Parcelamentos**, **Despesas Fixas** e **Variáveis** com status `pago`
- Todos os dados anteriores à data de referência

### 🔄 Marca como recebidos:
- **Ganhos** pendentes anteriores à data

## 📊 Resultado da operação

A função retorna um objeto `ZerarBancaResult` com:

```dart
class ZerarBancaResult {
  final int movimentosDeletados;        // Quantos movimentos foram deletados
  final int parcelamentosMantidos;      // Quantas parcelas serão mantidas
  final int parcelamentosCancelados;    // Quantas parcelas foram canceladas
  final String dataZerada;              // Data da operação (yyyy-MM-dd)
  final String mensagem;                // Mensagem descritiva
}
```

## ⚠️ Cuidados importantes

1. **Sem volta**: Esta operação não pode ser desfeita! Faça backup antes.
2. **Data crítica**: Escolha bem a data de referência - tudo antes dela será deletado.
3. **Confirmação**: Sempre peça confirmação do usuário antes de executar.
4. **Transação**: A operação usa `db.transaction()` para garantir integridade.

## 🧪 Teste

Exemplo simples para testar:

```dart
// Teste em um controlador ou página
Future<void> testarZerarBanca() async {
  final db = widget.dbService.getDatabase();
  final service = ZerarBancaService(db);
  
  try {
    final resultado = await service.zerarBanca(
      dataInicio: '2024-12-01',
    );
    
    print('✅ Sucesso: ${resultado.mensagem}');
    
    // Verificar que realmente funcionou
    final balanco = await BalancoRepository(db).resumoAno(2024);
    print('Saldo após zero: ${balanco.saldo}'); // Deve estar reduzido
  } catch (e) {
    print('❌ Erro: $e');
  }
}
```

## 🔗 Integração com seu projeto

1. Copie os 3 arquivos criados para suas pastas respectivas
2. Importe-os onde precisar
3. Se quiser adicionar ao menu/drawer:

```dart
// No seu drawer
ListTile(
  leading: const Icon(Icons.savings),
  title: const Text('Zerar Banca'),
  onTap: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ZerarBancaPage(dbService: dbService),
      ),
    );
  },
),
```

## 🛠️ Troubleshooting

### Erro: "Database locked"
- Aguarde outras operações terminarem
- Verifique se há outras transações em andamento

### Erro: "Foreign key violation"
- Isso não deve acontecer porque usamos `LEFT JOIN`
- Se acontecer, verifique a integridade do banco

### Nenhum registro foi deletado
- Verifique se existem movimentos antes da data
- Use um DatePicker para escolher a data corretamente

## 📝 SQL Queries Usadas

A função executa estas queries em uma transação:

```sql
-- 1. Delete movimentos antigos
DELETE FROM movimentos WHERE data < ?

-- 2. Update parcelamentos para manter vigentes
UPDATE parcelamentos SET status = 'pago' WHERE id NOT IN (
  SELECT id FROM parcelamentos 
  WHERE status = 'a_pagar' 
  AND ano_ref >= ? OR (ano_ref = ? AND mes_ref >= ?)
)

-- 3. Similar para despesas_fixas e despesas_variaveis

-- 4. Marcar ganhos como recebidos
UPDATE ganhos SET status = 'recebido' WHERE status = 'pendente' AND data_iso < ?
```

## 🤔 Perguntas Frequentes

**P: Posso recuperar os dados deletados?**
R: Não. Use um backup ou restore de banco anterior.

**P: E se eu zerar em data futura?**
R: Nenhum movimento futuro será deletado, apenas os passados.

**P: Os parcelamentos deletados podem ser recriados?**
R: Sim, você pode inserir novos parcelamentos após o zeramento.

**P: Funciona com cartão de crédito/débito integrado?**
R: Sim, o serviço trabalha com a tabela de movimentos que é a base.

---

**Criado por**: Copilot
**Data**: 2024-11-30
**Versão**: 1.0
