import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ana sayfa "Kaldığın Yerden Devam Et" durumu: son okunan ayet + son
/// kullanılan özellikler. İkisi de cihazda (shared_preferences) tutulur.

class LastReading {
  const LastReading({
    required this.surah,
    required this.surahName,
    required this.ayah,
    required this.progress,
  });
  final int surah;
  final String surahName;
  final int ayah;

  /// Surenin okunan kısmı, 0..1.
  final double progress;
}

class LastReadingNotifier extends Notifier<LastReading?> {
  static const _key = 'continue_last_reading';

  @override
  LastReading? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    final p = (await SharedPreferences.getInstance()).getStringList(_key);
    if (!ref.mounted) return;
    if (p == null || p.length != 4) return;
    final surah = int.tryParse(p[0]);
    final ayah = int.tryParse(p[2]);
    final progress = double.tryParse(p[3]);
    if (surah == null || ayah == null || progress == null) return;
    state = LastReading(
      surah: surah,
      surahName: p[1],
      ayah: ayah,
      progress: progress,
    );
  }

  Future<void> save(LastReading r) async {
    if (!ref.mounted) return;
    state = r;
    await (await SharedPreferences.getInstance()).setStringList(_key, [
      '${r.surah}',
      r.surahName,
      '${r.ayah}',
      r.progress.toStringAsFixed(3),
    ]);
  }
}

final lastReadingProvider = NotifierProvider<LastReadingNotifier, LastReading?>(
  LastReadingNotifier.new,
);

/// En son açılan özellik route'ları, yeniden eskiye (en fazla 6).
class RecentFeaturesNotifier extends Notifier<List<String>> {
  static const _key = 'continue_recent_features';
  static const _max = 6;

  @override
  List<String> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    final saved = (await SharedPreferences.getInstance()).getStringList(_key);
    if (!ref.mounted) return;
    // Yükleme bitmeden gelen record() kaybolmasın: yenileri öne koy.
    if (saved != null) {
      state = [
        ...state,
        ...saved.where((r) => !state.contains(r)),
      ].take(_max).toList();
    }
  }

  Future<void> record(String route) async {
    if (state.isNotEmpty && state.first == route) return;
    state = [route, ...state.where((r) => r != route)].take(_max).toList();
    await (await SharedPreferences.getInstance()).setStringList(_key, state);
  }
}

final recentFeaturesProvider =
    NotifierProvider<RecentFeaturesNotifier, List<String>>(
      RecentFeaturesNotifier.new,
    );
