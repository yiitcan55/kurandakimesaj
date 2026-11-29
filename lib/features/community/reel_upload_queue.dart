import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/backend_repositories.dart';

/// "Tamamlandı" bildiriminin üst bantta kalma süresi.
const kReelUploadDoneHold = Duration(seconds: 3);

/// Bu süre boyunca hiç ilerleme bildirilmezse iş "takıldı" sayılıp hataya düşer.
const kReelUploadStallTimeout = Duration(seconds: 60);

enum ReelUploadStatus { uploading, done, failed }

/// Ekrandan bağımsız bir yayın işi. [run] yalnız ekran KAPANMADAN yakalanmış
/// veriyi (bayt, yol, createPost argümanları) kullanmalı — widget/autoDispose
/// provider'a dokunmamalı, çünkü yayın ekranı iş kuyruğa girer girmez kapanır.
class ReelUploadTask {
  const ReelUploadTask({required this.run, this.cleanup});

  /// Yükle + `createPost`. `report(0..1)` toplam ilerlemeyi bildirir.
  final Future<void> Function(void Function(double) report) run;

  /// Geçici dosyaları siler: başarıda ya da başarısız iş kapatılınca.
  /// Hata anında ÇAĞRILMAZ — "Tekrar dene" aynı dosyayla yeniden yükler.
  final Future<void> Function()? cleanup;
}

class ReelUpload {
  const ReelUpload({
    required this.id,
    required this.status,
    this.progress = 0,
    this.message = '',
  });

  final int id;
  final ReelUploadStatus status;
  final double progress;
  final String message;

  ReelUpload copyWith({
    ReelUploadStatus? status,
    double? progress,
    String? message,
  }) => ReelUpload(
    id: id,
    status: status ?? this.status,
    progress: progress ?? this.progress,
    message: message ?? this.message,
  );
}

/// Reels yükleme kuyruğu — uygulama ömrü boyunca yaşar (autoDispose DEĞİL).
///
/// shortcut: yükleme uygulama sürecinde koşar; uygulama tamamen kapatılırsa
/// süren yükleme kaybolur (geçici video açılışta `MealVideoStore.sweepOrphan`
/// ile temizlenir). Kapanmaya dayanıklı yükleme gerekirse platformun arka plan
/// yükleyicisine (WorkManager / URLSession background) taşı.
class ReelUploadQueue extends Notifier<List<ReelUpload>> {
  final _tasks = <int, ReelUploadTask>{};
  final _owners = <int, String?>{};
  final _pending = <int>[];
  var _nextId = 0;
  var _running = false;
  final _timers = <Timer>{};

  /// Hesap değişince düşürülen ama o an koşmakta olan işler — sonuçları
  /// yok sayılır, dosyaları silinir.
  final _dropped = <int>{};

  @override
  List<ReelUpload> build() {
    ref.onDispose(() {
      for (final t in _timers) {
        t.cancel();
      }
    });
    // Çıkış / başka hesapla giriş: eski hesabın işleri yeni hesap adına
    // yayınlanmasın (yükleme ve createPost o anki oturumu kullanır).
    ref.listen(currentUserIdProvider, (prev, next) {
      if (prev != next) _dropForeign(next);
    });
    return const [];
  }

  String? get _uid => ref.read(currentUserIdProvider);

  int enqueue(ReelUploadTask task) {
    final id = _nextId++;
    _tasks[id] = task;
    _owners[id] = _uid;
    state = [...state, ReelUpload(id: id, status: ReelUploadStatus.uploading)];
    _pending.add(id);
    unawaited(_pump());
    return id;
  }

  void retry(int id) {
    final u = _find(id);
    if (u == null || u.status != ReelUploadStatus.failed) return;
    _update(
      id,
      (u) => u.copyWith(
        status: ReelUploadStatus.uploading,
        progress: 0,
        message: '',
      ),
    );
    _pending.add(id);
    unawaited(_pump());
  }

  void dismiss(int id) {
    final u = _find(id);
    if (u == null || u.status == ReelUploadStatus.uploading) return;
    final task = _tasks.remove(id);
    _owners.remove(id);
    _remove(id);
    if (u.status == ReelUploadStatus.failed) unawaited(_safeCleanup(task));
  }

  void _dropForeign(String? uid) {
    for (final u in [...state]) {
      if (_owners[u.id] == uid) continue;
      if (u.status == ReelUploadStatus.uploading && !_pending.contains(u.id)) {
        // shortcut: koşan yükleme iptal edilemiyor (dio CancelToken yok);
        // sonucu yok sayılır. Geçişin tam ortasında createPost yeni hesapla
        // gidebilir — gerekirse görevlere CancelToken geçir.
        _dropped.add(u.id);
        continue;
      }
      _pending.remove(u.id);
      final task = _tasks.remove(u.id);
      _owners.remove(u.id);
      _remove(u.id);
      if (u.status != ReelUploadStatus.done) unawaited(_safeCleanup(task));
    }
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (_pending.isNotEmpty) {
        await _runOne(_pending.removeAt(0));
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _runOne(int id) async {
    final task = _tasks[id];
    if (task == null) return;
    // Takılma bekçisi: ilerleme [kReelUploadStallTimeout] boyunca kıpırdamazsa
    // iş hataya düşer — yoksa ölü bir soket bandı "%37"de sonsuza dek tutar
    // ve sıradaki işleri bekletirdi.
    final stalled = Completer<void>();
    Timer? watchdog;
    void arm() {
      watchdog?.cancel();
      watchdog = Timer(kReelUploadStallTimeout, () {
        if (!stalled.isCompleted) {
          stalled.completeError(
            StateError('Bağlantı yavaş ya da kesildi. Tekrar dene.'),
          );
        }
      });
    }

    Object? error;
    try {
      arm();
      await Future.any([
        task.run((p) {
          arm();
          // %1 adım: her bayt paketinde rebuild etmemek için.
          final pct = (p.clamp(0.0, 1.0) * 100).floor() / 100;
          final u = ref.mounted ? _find(id) : null;
          if (u != null && u.progress != pct) {
            _update(id, (u) => u.copyWith(progress: pct));
          }
        }),
        stalled.future,
      ]);
    } catch (e) {
      error = e;
    } finally {
      watchdog?.cancel();
    }
    if (!ref.mounted) return;
    if (_dropped.remove(id)) {
      _tasks.remove(id);
      _owners.remove(id);
      _remove(id);
      await _safeCleanup(task);
      return;
    }
    if (error != null) {
      _update(
        id,
        (u) => u.copyWith(
          status: ReelUploadStatus.failed,
          message: _errorText(error!),
        ),
      );
      return;
    }
    _tasks.remove(id);
    _owners.remove(id);
    ref.invalidate(cloudReelsProvider);
    var direct = false;
    try {
      direct = await ref
          .read(publishesDirectlyProvider.future)
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
    if (!ref.mounted) return;
    _update(
      id,
      (u) => u.copyWith(
        status: ReelUploadStatus.done,
        progress: 1,
        message: publishedMessageFor(direct),
      ),
    );
    late final Timer t;
    t = Timer(kReelUploadDoneHold, () {
      _timers.remove(t);
      _remove(id);
    });
    _timers.add(t);
    unawaited(_safeCleanup(task));
  }

  static String _errorText(Object e) =>
      e is StateError ? e.message : 'Yükleme tamamlanamadı. Tekrar dene.';

  static Future<void> _safeCleanup(ReelUploadTask? t) async {
    try {
      await t?.cleanup?.call();
    } catch (_) {
      // Geçici dosya silinemese de yayın sonucu değişmez.
    }
  }

  ReelUpload? _find(int id) {
    for (final u in state) {
      if (u.id == id) return u;
    }
    return null;
  }

  void _update(int id, ReelUpload Function(ReelUpload) f) {
    // Uygulama/test kapsayıcısı kapandıktan sonra süren yükleme durum yazamaz.
    if (!ref.mounted) return;
    state = [for (final u in state) u.id == id ? f(u) : u];
  }

  void _remove(int id) {
    if (!ref.mounted || _find(id) == null) return;
    state = [
      for (final u in state)
        if (u.id != id) u,
    ];
  }
}

final reelUploadProvider = NotifierProvider<ReelUploadQueue, List<ReelUpload>>(
  ReelUploadQueue.new,
);
