import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/app/router.dart';

/// Ana ekran widget'ına dokunmak Android'de `homeWidget://…` derin bağlantısını
/// doğrudan router'a da iletir; eşleşen route yoksa "page not found" çıkar.
void main() {
  test('widget bağlantıları ilgili ekrana yönlenir', () {
    expect(widgetDeepLinkRedirect(Uri.parse('homeWidget://prayer')), '/prayer');
    expect(
      widgetDeepLinkRedirect(Uri.parse('homewidget://prayer/')),
      '/prayer',
    );
    expect(
      widgetDeepLinkRedirect(Uri.parse('homeWidget://ayah')),
      '/daily-ayah',
    );
  });

  test('normal uygulama yollarına dokunulmaz', () {
    expect(widgetDeepLinkRedirect(Uri.parse('/home')), isNull);
    expect(widgetDeepLinkRedirect(Uri.parse('/prayer')), isNull);
  });
}
