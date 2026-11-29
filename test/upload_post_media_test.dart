import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';

/// `uploadPostMedia` yardımcıları: HTTP hatası → kullanıcıya doğru Türkçe
/// mesaj (4xx'te "bağlantını kontrol et" demez); gövde tembel parçalanır.
void main() {
  DioException err(DioExceptionType type, [int? status]) => DioException(
    requestOptions: RequestOptions(path: '/x'),
    type: type,
    response: status == null
        ? null
        : Response(
            requestOptions: RequestOptions(path: '/x'),
            statusCode: status,
          ),
  );

  test('bağlantı hataları bağlantı mesajı verir', () {
    for (final t in [
      DioExceptionType.connectionError,
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
    ]) {
      expect(uploadFailureMessage(err(t)), contains('Bağlantı'));
    }
  });

  test('yetki / boyut hataları bağlantıyı suçlamaz', () {
    final auth = uploadFailureMessage(err(DioExceptionType.badResponse, 403));
    expect(auth, contains('izni reddedildi'));
    expect(auth, isNot(contains('Bağlantı')));
    expect(
      uploadFailureMessage(err(DioExceptionType.badResponse, 413)),
      contains('büyük'),
    );
    expect(
      uploadFailureMessage(err(DioExceptionType.badResponse, 500)),
      contains('500'),
    );
  });

  test(
    'gövde 64 KB parçalara bölünür ve birleşince aynı baytları verir',
    () async {
      final bytes = Uint8List.fromList(List.generate(200000, (i) => i % 251));
      final chunks = await uploadChunks(bytes).toList();
      expect(chunks.length, 4);
      expect(chunks.first.length, 64 * 1024);
      expect(chunks.expand((c) => c).toList(), bytes);
    },
  );
}
