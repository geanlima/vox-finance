/// Plural em português, para acabar com o `5 cartão(ões)`.
///
/// O parênteses é um marcador imediato de software caseiro em pt-BR, e a UI
/// estava cheia dele: `3 vencimento(s)`, `2 métrica(s) mensal(is) ativa(s)`,
/// `+ 1 outra(s) em Métricas`. Como quem escreve a frase já sabe as duas
/// formas, basta passar as duas.
///
/// ```dart
/// contar(5, 'cartão', 'cartões')          // "5 cartões"
/// contar(1, 'cartão', 'cartões')          // "1 cartão"
/// '${contar(n, 'métrica', 'métricas')} '
/// '${plural(n, 'mensal ativa', 'mensais ativas')}'
/// ```
///
/// Zero é plural em português ("0 cartões"), que é o que `n == 1` já entrega.
String plural(int n, String um, String varios) => n == 1 ? um : varios;

/// O número junto da palavra já flexionada: `contar(3, 'parcela', 'parcelas')`
/// → `"3 parcelas"`.
String contar(int n, String um, String varios) =>
    '$n ${plural(n, um, varios)}';
