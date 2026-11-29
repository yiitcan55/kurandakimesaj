/// Türkçe büyük/küçük harf dönüşümü. Dart'ın `toLowerCase`/`toUpperCase`'i
/// dilden bağımsızdır: 'I'→'i' (doğrusu 'ı'), 'İ'→'i̇' (birleşik nokta),
/// 'i'→'I' (doğrusu 'İ') üretir.
String trLower(String s) =>
    s.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();

String trUpper(String s) =>
    s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

/// Arama anahtarı: Türkçe küçültme + şapka katlama ("İhlâs" ~ "ihlas").
String trSearchKey(String s) => trLower(
  s.trim(),
).replaceAll('â', 'a').replaceAll('î', 'i').replaceAll('û', 'u');
