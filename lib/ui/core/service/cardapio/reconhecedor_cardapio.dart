import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:vox_finance/ui/core/service/cardapio/cardapio_parser.dart';

/// O que saiu da leitura de uma foto de cardápio.
class LeituraCardapio {
  /// Os itens reconhecidos, já na ordem de leitura do papel, cada um com a
  /// região que ocupa na foto.
  final List<ItemCardapioPosicionado> itens;

  /// Caminho da imagem lida. Fica para diagnóstico e mensagens.
  final String caminhoImagem;

  /// Os bytes da imagem, como estão no arquivo.
  ///
  /// A tela desenha a partir daqui, e não de um `Image.file`, por uma razão
  /// prática: o arquivo vem do `image_picker`, vive no cache do app e pode
  /// sumir ou ficar inacessível entre a leitura e a hora de mostrar — e o
  /// sintoma disso é tela preta, sem erro nenhum. Os bytes já foram lidos
  /// para medir a imagem; segurá-los enquanto o usuário confere custa alguns
  /// MB e tira o sistema de arquivos do caminho.
  final Uint8List? bytesImagem;

  /// Tamanho em pixels da imagem lida.
  ///
  /// As caixas do OCR vêm nessas coordenadas; sem o tamanho não dá para
  /// converter para a tela, e a marcação sairia deslocada.
  final double larguraImagem;
  final double alturaImagem;

  /// O texto cru que o OCR enxergou.
  ///
  /// Vai junto de propósito: quando a lista sai vazia, é a única forma de o
  /// usuário saber se o problema foi a foto (texto cru também vazio ou
  /// embaralhado) ou o pareamento (texto bom, itens de menos). Sem isso a
  /// tela só sabe dizer "não achei nada", que não ajuda ninguém.
  final String textoBruto;

  const LeituraCardapio({
    required this.itens,
    required this.textoBruto,
    required this.caminhoImagem,
    required this.larguraImagem,
    required this.alturaImagem,
    this.bytesImagem,
  });

  /// Dá para desenhar as marcações em cima da foto?
  bool get temImagem =>
      bytesImagem != null && larguraImagem > 0 && alturaImagem > 0;

  bool get vazia => itens.isEmpty;

  /// Só os itens, sem a geometria.
  List<ItemCardapio> get apenasItens =>
      itens.map((e) => e.item).toList(growable: false);
}

/// Quem transforma a foto de um cardápio em itens com preço.
///
/// É interface, e não uma função, porque a decisão de como reconhecer ainda
/// vai mudar: hoje roda tudo no aparelho com o ML Kit, de graça e offline;
/// mais à frente deve entrar um "melhorar com IA" que manda o texto para a
/// API e acerta mais em cardápio de layout solto. Com a interface no meio,
/// essa troca não encosta na tela de revisão.
abstract interface class ReconhecedorCardapio {
  /// Lê a imagem em [caminhoImagem].
  ///
  /// Lista vazia significa "não achei item nenhum", não erro. Falha de
  /// verdade (imagem ilegível pelo motor, plugin ausente) lança
  /// [ReconhecimentoCardapioException].
  Future<LeituraCardapio> reconhecer(String caminhoImagem);
}

/// Reconhecimento no próprio aparelho, com o ML Kit.
///
/// Só funciona em Android e iOS: o plugin de OCR não tem implementação web.
/// Quem chama precisa barrar antes, porque aqui a falha viria como exceção
/// de plugin, que não diz nada ao usuário.
class ReconhecedorCardapioLocal implements ReconhecedorCardapio {
  const ReconhecedorCardapioLocal();

  @override
  Future<LeituraCardapio> reconhecer(String caminhoImagem) async {
    final reconhecedor = TextRecognizer(
      script: TextRecognitionScript.latin,
    );

    try {
      final texto = await reconhecedor.processImage(
        InputImage.fromFilePath(caminhoImagem),
      );
      final imagem = await _lerImagem(caminhoImagem);

      return LeituraCardapio(
        itens: extrairItensCardapioComRegiao(_linhasCom(texto)),
        textoBruto: texto.text,
        caminhoImagem: caminhoImagem,
        larguraImagem: imagem.largura,
        alturaImagem: imagem.altura,
        bytesImagem: imagem.bytes,
      );
    } catch (e) {
      throw ReconhecimentoCardapioException('$e');
    } finally {
      // Fechar sempre: o reconhecedor segura um modelo nativo, e vazar um por
      // foto acaba derrubando o app depois de alguns cardápios.
      await reconhecedor.close();
    }
  }

  /// Lê os bytes do arquivo e mede a imagem, numa passada só.
  ///
  /// Medir exige decodificar; já que a decodificação acontece, os bytes
  /// voltam junto para a tela desenhar deles. É o mesmo arquivo que o ML Kit
  /// recebeu, então as caixas do OCR e a imagem exibida concordam sobre onde
  /// fica cada coisa.
  Future<_ImagemLida> _lerImagem(String caminho) async {
    try {
      final bytes = await File(caminho).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final quadro = await codec.getNextFrame();
      final imagem = quadro.image;
      final largura = imagem.width.toDouble();
      final altura = imagem.height.toDouble();

      // Soltar na hora: a foto da câmera decodificada passa de 40 MB, e
      // segurar isso enquanto o usuário revisa o cardápio inteiro é pedir
      // para o app ser morto no meio. Os bytes codificados, que ficam, são
      // uma fração disso.
      imagem.dispose();
      codec.dispose();

      return _ImagemLida(bytes: bytes, largura: largura, altura: altura);
    } catch (_) {
      // Mostrar a foto é conferência, não a leitura em si. Falhar aqui não
      // pode derrubar os itens já reconhecidos: a tela avisa que não dá
      // para desenhar em cima da foto e segue.
      return const _ImagemLida(bytes: null, largura: 0, altura: 0);
    }
  }

  /// Achata os blocos do ML Kit em linhas com a caixa de cada uma.
  ///
  /// O nível de linha, e não o de bloco: num cardápio em colunas o bloco
  /// inteiro é "todos os nomes da seção", e a caixa dele não serve para
  /// achar de que preço cada nome está ao lado.
  List<LinhaReconhecida> _linhasCom(RecognizedText texto) {
    final linhas = <LinhaReconhecida>[];

    for (final bloco in texto.blocks) {
      for (final linha in bloco.lines) {
        final caixa = linha.boundingBox;
        linhas.add(LinhaReconhecida(
          texto: linha.text,
          esquerda: caixa.left,
          topo: caixa.top,
          direita: caixa.right,
          base: caixa.bottom,
        ));
      }
    }

    return linhas;
  }
}

/// O motor de OCR não conseguiu ler a imagem.
class ReconhecimentoCardapioException implements Exception {
  final String motivo;

  const ReconhecimentoCardapioException(this.motivo);

  @override
  String toString() => 'Não foi possível ler a imagem: $motivo';
}

/// Os bytes de uma foto e o tamanho dela.
class _ImagemLida {
  final Uint8List? bytes;
  final double largura;
  final double altura;

  const _ImagemLida({
    required this.bytes,
    required this.largura,
    required this.altura,
  });
}
