import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';
import 'package:kurandakimesaj/features/community/reel_upload_queue.dart';

/// Arka plan Reels yükleme kuyruğu: ekran kapandıktan sonra da yükleme sürer,
/// ilerleme üst banda yansır, bitince kısa süre "tamamlandı" kalır.
class _Uid extends Notifier<String?> {
  @override
  String? build() => 'user-a';
  void set(String? v) => state = v;
}

final _uid = NotifierProvider<_Uid, String?>(_Uid.new);

void main() {
  late ProviderContainer c;
  setUp(() {
    c = ProviderContainer(
      overrides: [
        publishesDirectlyProvider.overrideWith((ref) async => false),
        currentUserIdProvider.overrideWith((ref) => ref.watch(_uid)),
      ],
    );
  });
  tearDown(() => c.dispose());

  ReelUploadQueue q() => c.read(reelUploadProvider.notifier);
  List<ReelUpload> s() => c.read(reelUploadProvider);

  testWidgets(
    'ilerleme %1 adımla yansır, bitince tamamlandı → 3 sn sonra düşer',
    (tester) async {
      final gate = Completer<void>();
      late void Function(double) report;
      var cleaned = 0;
      q().enqueue(
        ReelUploadTask(
          run: (r) async {
            report = r;
            await gate.future;
          },
          cleanup: () async => cleaned++,
        ),
      );
      await tester.pump();
      expect(s().single.status, ReelUploadStatus.uploading);
      expect(s().single.progress, 0);

      report(0.421);
      expect(s().single.progress, closeTo(0.42, 1e-9));
      final before = s();
      report(0.424); // aynı yüzde → durum değişmez (gereksiz rebuild yok)
      expect(identical(before, s()), isTrue);

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(s().single.status, ReelUploadStatus.done);
      expect(s().single.progress, 1);
      expect(s().single.message, contains('incelemeye alındı'));
      expect(cleaned, 1);

      await tester.pump(kReelUploadDoneHold);
      expect(s(), isEmpty);
    },
  );

  testWidgets(
    'hata: dosya korunur, retry yeniden çalıştırır, dismiss temizler',
    (tester) async {
      var attempts = 0;
      var cleaned = 0;
      q().enqueue(
        ReelUploadTask(
          run: (_) async {
            attempts++;
            if (attempts == 1) throw StateError('Bağlantı yok.');
          },
          cleanup: () async => cleaned++,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(s().single.status, ReelUploadStatus.failed);
      expect(s().single.message, 'Bağlantı yok.');
      expect(cleaned, 0);

      q().retry(s().single.id);
      await tester.pump();
      await tester.pump();
      expect(attempts, 2);
      expect(s().single.status, ReelUploadStatus.done);
      expect(cleaned, 1);
      await tester.pump(kReelUploadDoneHold);

      // Başarısız bir işi kapatmak dosyayı siler ve listeden düşürür.
      q().enqueue(
        ReelUploadTask(
          run: (_) async => throw Exception('x'),
          cleanup: () async => cleaned++,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(s().single.status, ReelUploadStatus.failed);
      q().dismiss(s().single.id);
      await tester.pump();
      expect(s(), isEmpty);
      expect(cleaned, 2);
    },
  );

  testWidgets('işler sırayla çalışır — ikincisi birincisi bitmeden başlamaz', (
    tester,
  ) async {
    final first = Completer<void>();
    final order = <String>[];
    q().enqueue(
      ReelUploadTask(
        run: (_) async {
          order.add('a-start');
          await first.future;
          order.add('a-end');
        },
      ),
    );
    q().enqueue(ReelUploadTask(run: (_) async => order.add('b')));
    await tester.pump();
    expect(order, ['a-start']);
    expect(s().length, 2);
    first.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(order, ['a-start', 'a-end', 'b']);
    await tester.pump(kReelUploadDoneHold);
  });

  testWidgets('hesap değişince bekleyen/başarısız işler düşer, dosya silinir; '
      'eski hesabın işi yeni hesapla çalıştırılmaz', (tester) async {
    final gate = Completer<void>();
    var ranB = 0;
    var cleaned = 0;
    q().enqueue(ReelUploadTask(run: (_) => gate.future));
    q().enqueue(
      ReelUploadTask(run: (_) async => ranB++, cleanup: () async => cleaned++),
    );
    await tester.pump();
    c.read(_uid.notifier).set('user-b'); // çıkış + başka hesapla giriş
    await tester.pump();
    gate.complete();
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(ranB, 0);
    expect(cleaned, 1);
    expect(s().where((u) => u.status == ReelUploadStatus.uploading), isEmpty);
    await tester.pump(kReelUploadDoneHold);
  });

  testWidgets('ilerleme durursa (takılan bağlantı) iş hataya düşer ve sıradaki '
      'iş başlar', (tester) async {
    var ranNext = false;
    q().enqueue(ReelUploadTask(run: (_) => Completer<void>().future));
    q().enqueue(ReelUploadTask(run: (_) async => ranNext = true));
    await tester.pump();
    await tester.pump(kReelUploadStallTimeout);
    await tester.pump();
    await tester.pump();
    expect(s().first.status, ReelUploadStatus.failed);
    expect(s().first.message, contains('Bağlantı'));
    expect(ranNext, isTrue);
    await tester.pump(kReelUploadDoneHold);
  });
}
