import 'package:flutter_test/flutter_test.dart';
import 'package:kurandakimesaj/data/backend_repositories.dart';

void main() {
  test('FeedPost.fromMap yazar avatarını profiles embed\'inden okur', () {
    final withAvatar = FeedPost.fromMap({
      'id': '1',
      'profiles': {'display_name': 'Ali', 'avatar_url': 'https://x/a.jpg'},
    }, myId: null);
    expect(withAvatar.authorAvatarUrl, 'https://x/a.jpg');
    expect(FeedPost.fromMap({'id': '2'}, myId: null).authorAvatarUrl, isNull);
  });

  test('kullanıcı adı: embed\'den okunur, kural DB ile aynı', () {
    final post = FeedPost.fromMap({
      'id': '1',
      'profiles': {'display_name': 'Ali', 'username': 'ali_4821'},
    }, myId: null);
    expect(post.authorUsername, 'ali_4821');
    final comment = Comment.fromMap({
      'id': 'c1',
      'profiles': {'display_name': 'Ali', 'username': 'ali.k'},
    });
    expect(comment.authorUsername, 'ali.k');

    final p = ProfileRepository.usernamePattern;
    for (final ok in ['ali', 'ali_4821', 'a.b_c', 'abcdefghij0123456789']) {
      expect(p.hasMatch(ok), isTrue, reason: ok);
    }
    for (final bad in ['al', 'Ali', 'ali kaya', 'ayşe', '@ali', 'a' * 21]) {
      expect(p.hasMatch(bad), isFalse, reason: bad);
    }
  });

  group('FeedPost.fromMap — thumbnailUrl önceliği', () {
    test(
      'thumbnail_url yokken media_url\'e düşer (profil ızgarası boş kalmasın)',
      () {
        final post = FeedPost.fromMap({
          'id': '1',
          'media_url': 'https://x/a.png',
        }, myId: null);
        expect(post.thumbnailUrl, 'https://x/a.png');
      },
    );

    test('thumbnail_url varsa media_url yerine o kazanır', () {
      final post = FeedPost.fromMap({
        'id': '1',
        'thumbnail_url': 'https://x/t.png',
        'media_url': 'https://x/a.png',
      }, myId: null);
      expect(post.thumbnailUrl, 'https://x/t.png');
    });
  });

  group('FeedPost.fromMap — isPending ("İncelemede" rozeti)', () {
    test('status "pending" ise isPending true döner', () {
      final post = FeedPost.fromMap({
        'id': '1',
        'status': 'pending',
      }, myId: null);
      expect(post.isPending, isTrue);
    });

    test(
      'status kolonu SELECT\'te yoksa varsayılan "approved" kabul edilir',
      () {
        final post = FeedPost.fromMap({'id': '1'}, myId: null);
        expect(post.isPending, isFalse);
      },
    );
  });
}
