# ⚡ Quick Start - Zerar Banca

## 🏃 5 Minutos para Começar

### Opção 1️⃣: Usar direto (Mais rápido)

```dart
import 'lib/v2/infrastructure/services/zerar_banca_service.dart';

// 1. Obter database
final db = widget.dbService.getDatabase();

// 2. Criar serviço
final service = ZerarBancaService(db);

// 3. Executar
final resultado = await service.zerarBanca(
  dataInicio: '2024-12-01', // ou deixar vazio para usar hoje
);

// 4. Usar resultado
print('✅ ${resultado.mensagem}');
print('Deletados: ${resultado.movimentosDeletados}');
print('Mantidos: ${resultado.parcelamentosMantidos}');
```

---

### Opção 2️⃣: Com UseCase (Recomendado)

```dart
import 'lib/v2/infrastructure/services/zerar_banca_service.dart';
import 'lib/v2/application/usecases/zerar_banca_usecase.dart';

final db = widget.dbService.getDatabase();
final service = ZerarBancaService(db);
final usecase = ZerarBancaUseCase(service);

// Executar
final resultado = await usecase.execute(
  dataInicio: '2024-12-01',
);
```

---

### Opção 3️⃣: Com UI (Mais completo)

```dart
import 'lib/v2/presentation/pages/balanco/zerar_banca_page.dart';

// No seu drawer/menu:
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (_) => ZerarBancaPage(dbService: widget.dbService),
  ),
);
```

---

## 🎮 Testando no Emulador

A app já está rodando! Você pode:

**Ver logs em tempo real:**
```bash
# O flutter run já está em execução, vê os logs na mesma janela
```

**Hot Reload (atualizar sem perder state):**
```bash
r
```

**Hot Restart (reiniciar app):**
```bash
R
```

**Parar app:**
```bash
q
```

---

## 📱 Na Interface da App

1. Adicione ao menu/drawer:
```dart
ListTile(
  leading: Icon(Icons.savings),
  title: Text('Zerar Banca'),
  onTap: () => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ZerarBancaPage(dbService: dbService),
    ),
  ),
)
```

2. Clique em "Zerar Banca"
3. Escolha a data
4. Confirme
5. Pronto! ✅

---

## 🔍 Verificar Resultado

```dart
// Após zeramento, o saldo será recalculado:
final balanco = await BalancoRepository(db).resumoAno(2024);

print('Saldo após zero: ${balanco.saldo} centavos');
// Deve ser reduzido significativamente

// Parcelamentos vigentes continuam:
final parcelamentos = await ParcelamentosRepository(db)
    .listarNoMes(2024, 12); // Continuarão aqui
```

---

## ⚠️ Cuidados

```dart
// 1. SEMPRE fazer confirmação do usuário
showDialog(
  context: context,
  builder: (ctx) => AlertDialog(
    title: Text('⚠️ Tem certeza?'),
    content: Text('Esta ação não pode ser desfeita!'),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx),
        child: Text('Cancelar'),
      ),
      ElevatedButton(
        onPressed: () {
          zerarBanca();
          Navigator.pop(ctx);
        },
        child: Text('Zerar'),
      ),
    ],
  ),
);

// 2. SEMPRE fazer backup antes
await fazerBackup();

// 3. SEMPRE tratar erros
try {
  await zerarBanca();
} catch (e) {
  print('Erro: $e');
  // Restaurar backup
}
```

---

## 📊 O que acontece

| Tabela | Antes | Depois |
|--------|-------|--------|
| movimentos | 100 registros | ❌ Deletados (antes da data) |
| parcelamentos | 15 | ✅ 12 vigentes, 3 marcados como pago |
| despesas_fixas | 20 | ✅ 5 vigentes, 15 marcados como pago |
| ganhos | 10 pendentes | ✅ 7 recebidos, 3 pendentes |

---

## 🧪 Teste Rápido

```dart
// Adicione isto num button temporário:
onPressed: () async {
  final db = dbService.getDatabase();
  final service = ZerarBancaService(db);
  
  try {
    final resultado = await service.zerarBanca(
      dataInicio: '2024-12-01',
    );
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('✅ ${resultado.mensagem}')),
    );
  } catch (e) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('❌ Erro: $e')),
    );
  }
},
```

---

## 🚀 Próximo Passo

Adicione ao seu menu e use! Consulte `ZERAR_BANCA_DOCUMENTACAO.md` para:
- API completa
- Mais exemplos
- Troubleshooting
- FAQ

---

## 🎓 Estrutura de Código

```
Seu código → ZerarBancaPage (UI)
              ↓
         ZerarBancaUseCase (Clean Arch)
              ↓
         ZerarBancaService (Business Logic)
              ↓
         Database (Transação atômica)
```

---

## ✅ Checklist de Uso

- [ ] Importou o serviço
- [ ] Criou instância do serviço
- [ ] Pede confirmação ao usuário
- [ ] Trata erros com try/catch
- [ ] Faz backup antes (opcional)
- [ ] Exibe resultado ao usuário
- [ ] Testa com dados reais

---

## 💬 Dúvidas Rápidas

**P: Pode desfazer?**
R: Não! Faça backup antes.

**P: Qual data escolher?**
R: A data a partir da qual quer manter débitos parcelados.

**P: Vai deletar tudo?**
R: Não! Mantém parcelamentos e débitos vigentes.

**P: Como restaurar?**
R: Restaurar backup ou refazer manualmente.

**P: Quanto tempo leva?**
R: Millisegundos (muito rápido)

---

## 🎊 Pronto!

Você tem tudo que precisa para usar a funcionalidade Zerar Banca!

```
✅ Serviço pronto
✅ UseCase pronto
✅ UI pronta
✅ Testes prontos
✅ Documentação pronta
✅ Exemplos prontos
✅ App rodando!
```

**Comece agora!** 🚀
