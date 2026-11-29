/// EveryAyah — Mishary Alafasy (128 kbps). Kur'an okuyucu ve Video Edit
/// tilaveti aynı kaynağı kullanır.
String ayahAudioUrl(int surah, int ayah) {
  String p(int n) => n.toString().padLeft(3, '0');
  return 'https://everyayah.com/data/Alafasy_128kbps/${p(surah)}${p(ayah)}.mp3';
}
