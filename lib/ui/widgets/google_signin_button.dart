import 'package:flutter/material.dart';

class GoogleSignInButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const GoogleSignInButton({super.key, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48, // altura padrão
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          side: const BorderSide(color: Color(0xFFDDDDDD), width: 1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Asset local, nao `Image.network`.
            //
            // O logo vinha de `developers.google.com`, que nao manda
            // `Access-Control-Allow-Origin`. No Android isso passa, porque
            // requisicao nativa nao olha CORS; na web o navegador bloqueia,
            // a imagem falha com `statusCode: 0` e o Flutter pinta no lugar
            // dela aquele retangulo vermelho de erro -- largo o bastante
            // para estourar esta Row em 427 pixels. Os dois defeitos eram o
            // mesmo download barrado.
            Image.asset('assets/google_g.png', height: 20),
            const SizedBox(width: 12),
            // `Flexible` para que nada aqui dentro consiga estourar a linha
            // de novo, venha o que vier no lugar do texto.
            const Flexible(
              child: Text(
                "Entrar com Google",
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  // Preto fixo de proposito: o botao do Google tem fundo
                  // branco por diretriz de marca nos dois temas, entao o
                  // texto escuro aqui esta correto e nao deve virar
                  // `onSurface`.
                  color: Colors.black87,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
