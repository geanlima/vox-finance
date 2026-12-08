# 🔗 Guia de Integração - Adicionar ao Menu/Drawer

## 🎯 Como Adicionar Zerar Banca ao seu App

### Local 1️⃣: No Drawer Principal

Encontre seu drawer (geralmente em um arquivo principal):

```dart
// Exemplo: lib/v2/widgets/v2_drawer.dart

import 'package:flutter/material.dart';
import '../presentation/pages/balanco/zerar_banca_page.dart';
import '../infrastructure/db/db_service_v2.dart';

class V2Drawer extends StatelessWidget {
  final DbServiceV2 dbService;

  const V2Drawer({
    Key? key,
    required this.dbService,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          // ... seus outros itens ...
          
          // ⭐ ADICIONE ISTO:
          ListTile(
            leading: Icon(Icons.savings, color: Colors.green),
            title: Text('Zerar Banca'),
            subtitle: Text('Reset do saldo bancário'),
            onTap: () {
              Navigator.pop(context); // Fecha drawer
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ZerarBancaPage(
                    dbService: dbService,
                  ),
                ),
              );
            },
          ),
          
          Divider(),
          
          // ... seus outros itens ...
        ],
      ),
    );
  }
}
```

---

### Local 2️⃣: Em um Menu de Configurações

```dart
// Exemplo: lib/v2/presentation/pages/settings/settings_page.dart

class SettingsPage extends StatelessWidget {
  final DbServiceV2 dbService;

  const SettingsPage({required this.dbService});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Configurações')),
      body: ListView(
        children: [
          // ... seus outros settings ...
          
          // ⭐ SEÇÃO DE BANCO
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'BANCO & FINANÇAS',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey[600],
              ),
            ),
          ),
          
          ListTile(
            leading: Icon(Icons.savings),
            title: Text('Zerar Banca'),
            subtitle: Text('Reset do saldo bancário'),
            trailing: Icon(Icons.arrow_forward),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ZerarBancaPage(
                    dbService: dbService,
                  ),
                ),
              );
            },
          ),
          
          // ... seus outros settings ...
        ],
      ),
    );
  }
}
```

---

### Local 3️⃣: Em um Floating Action Button (FAB)

```dart
// Para quick access

class MyPage extends StatelessWidget {
  final DbServiceV2 dbService;

  const MyPage({required this.dbService});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // ... seu conteúdo ...
      
      floatingActionButton: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          // ⭐ ZERAR BANCA FAB
          FloatingActionButton(
            heroTag: 'zerar_banca',
            backgroundColor: Colors.red,
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ZerarBancaPage(
                    dbService: dbService,
                  ),
                ),
              );
            },
            child: Icon(Icons.savings),
            tooltip: 'Zerar Banca',
          ),
          
          SizedBox(height: 10),
          
          // Seu FAB existente
          FloatingActionButton(
            onPressed: () {},
            child: Icon(Icons.add),
          ),
        ],
      ),
    );
  }
}
```

---

### Local 4️⃣: Em um Menu de Ações (PopupMenu)

```dart
// Exemplo: AppBar com PopupMenu

class MyAppBar extends StatelessWidget {
  final DbServiceV2 dbService;

  const MyAppBar({required this.dbService});

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: Text('Meu App'),
      actions: [
        PopupMenuButton<String>(
          onSelected: (String value) {
            if (value == 'zerar_banca') {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ZerarBancaPage(
                    dbService: dbService,
                  ),
                ),
              );
            }
          },
          itemBuilder: (BuildContext context) => [
            // ⭐ ZERAR BANCA OPTION
            PopupMenuItem<String>(
              value: 'zerar_banca',
              child: Row(
                children: [
                  Icon(Icons.savings, color: Colors.green),
                  SizedBox(width: 8),
                  Text('Zerar Banca'),
                ],
              ),
            ),
            // ... outros menus ...
          ],
        ),
      ],
    );
  }
}
```

---

### Local 5️⃣: Em um Dashboard/Home

```dart
// Exemplo: lib/v2/presentation/pages/home/home_page.dart

class HomePage extends StatelessWidget {
  final DbServiceV2 dbService;

  const HomePage({required this.dbService});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            // ... seus cards e gráficos ...
            
            // ⭐ CARD DE AÇÕES RÁPIDAS
            Padding(
              padding: EdgeInsets.all(16),
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ações Rápidas',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      SizedBox(height: 12),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: NeverScrollableScrollPhysics(),
                        children: [
                          _ActionCard(
                            icon: Icons.savings,
                            label: 'Zerar Banca',
                            color: Colors.red,
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ZerarBancaPage(
                                    dbService: dbService,
                                  ),
                                ),
                              );
                            },
                          ),
                          // ... outros cards ...
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionCard({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Card(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 32, color: color),
            SizedBox(height: 8),
            Text(label, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
```

---

## 📝 Imports Necessários

```dart
// No topo do arquivo onde você adicionar:

import 'package:flutter/material.dart';
import 'lib/v2/presentation/pages/balanco/zerar_banca_page.dart';
import 'lib/v2/infrastructure/db/db_service_v2.dart';
```

---

## ✅ Checklist de Integração

- [ ] Copiei os 3 arquivos principais para as pastas corretas
- [ ] Criei `ZerarBancaPage` em `lib/v2/presentation/pages/balanco/`
- [ ] Criei `ZerarBancaUseCase` em `lib/v2/application/usecases/`
- [ ] Criei `ZerarBancaService` em `lib/v2/infrastructure/services/`
- [ ] Adicionei a importação no arquivo do drawer/menu
- [ ] Testei o navegação com hot reload
- [ ] Cliquei no botão e a page abriu
- [ ] Escolhi uma data e cliquei em "Zerar Banca"
- [ ] Dialog de confirmação apareceu
- [ ] Confirmei a operação
- [ ] Resultado apareceu com sucesso

---

## 🧪 Testar Integração

Depois de adicionar:

```dart
// No seu main.dart ou scaffold:

// 1. Abra o app
flutter run

// 2. Clique em "Zerar Banca" no menu

// 3. Escolha uma data (ex: 2024-12-01)

// 4. Clique em "⚠️ ZERAR BANCA AGORA"

// 5. Confirme no dialog

// 6. Veja o resultado ✅
```

---

## 🎨 Personalizações Opcionais

### Mudar Cor do Ícone

```dart
// Em vez de:
Icon(Icons.savings)

// Use:
Icon(Icons.savings, color: Colors.amber[700])
```

### Mudar Rótulo

```dart
// Em vez de:
'Zerar Banca'

// Use:
'Reset Financeiro'
// ou
'Nova Começada'
// ou
'Zerar Saldo'
```

### Adicionar Descrição

```dart
ListTile(
  leading: Icon(Icons.savings),
  title: Text('Zerar Banca'),
  subtitle: Text('Reset do saldo - Mantém parcelamentos'), // ⭐ NOVO
  onTap: () { /* ... */ },
)
```

---

## 🚀 Próximas Melhorias (Opcionais)

```dart
// 1. Adicionar shortcut do teclado
// 2. Adicionar notificação de sucesso
// 3. Adicionar analytics/logging
// 4. Adicionar undo (restore backup)
// 5. Adicionar agendamento automático
// 6. Adicionar relatório visual
// 7. Adicionar exportação de dados
```

---

## 🆘 Troubleshooting de Integração

### Error: "Cannot find ZerarBancaPage"
```dart
// Verifique se o arquivo existe em:
// lib/v2/presentation/pages/balanco/zerar_banca_page.dart

// E se a importação está correta:
import 'lib/v2/presentation/pages/balanco/zerar_banca_page.dart';
// Ou para import relativo:
import '../../pages/balanco/zerar_banca_page.dart';
```

### Error: "dbService is not provided"
```dart
// Certifique-se de passar dbService:
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (_) => ZerarBancaPage(
      dbService: dbService, // ✅ Necessário
    ),
  ),
);
```

### App não recarrega após hot reload
```dart
// Use hot restart:
R

// Ou recompile:
flutter run
```

---

## 📱 Resultado Final

Depois de integrado, seu app terá:

✅ Novo menu "Zerar Banca"
✅ Interface bonita e intuitiva
✅ Confirmação de segurança
✅ Resultado visual
✅ Pronto para produção

---

**Integração Completa! 🎉**

Agora você pode usar a funcionalidade Zerar Banca em seu app!
