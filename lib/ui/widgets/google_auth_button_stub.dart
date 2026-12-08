import 'package:flutter/widgets.dart';

class GoogleWebAuth {
  static Stream<String> get idTokens => const Stream.empty();
  static Stream<String> get messages => const Stream.empty();
  static void prompt() {}
}

Widget buildGoogleWebButton() => const SizedBox.shrink();
