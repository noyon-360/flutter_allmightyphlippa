import 'package:flutter_almightyflippa/features/video/models/video_status_request_model.dart';
import 'package:flutter_almightyflippa/features/viewer_profiles/models/viewer_profile.dart';
import 'package:flutter_almightyflippa/features/viewer_profiles/utils/profile_start.dart';
import 'package:flutter_almightyflippa/features/viewer_profiles/widgets/profile_avatar.dart';
import 'package:flutter_test/flutter_test.dart';

ViewerProfile p(String id, {bool main = false}) =>
    ViewerProfile(id: id, name: id, avatar: 'avatar_01', isDefault: main);

void main() {
  group('decideProfileStart', () {
    final main = p('main', main: true);
    final kids = p('kids');

    test('one profile: never ask', () {
      final r = decideProfileStart([main], null, askWhenSeveral: true);
      expect(r.showPicker, isFalse);
      expect(r.profile?.id, 'main');
    });

    test('several profiles at app start: ask', () {
      expect(
        decideProfileStart([main, kids], 'kids', askWhenSeveral: true).showPicker,
        isTrue,
      );
    });

    test('several, chosen on this device, not app start: keep it', () {
      final r = decideProfileStart([main, kids], 'kids', askWhenSeveral: false);
      expect(r.showPicker, isFalse);
      expect(r.profile?.id, 'kids');
    });

    test('several, saved one deleted elsewhere: ask', () {
      expect(
        decideProfileStart([main, kids], 'gone', askWhenSeveral: false).showPicker,
        isTrue,
      );
    });

    test('list not available: go in with the backend default', () {
      final r = decideProfileStart([], 'kids', askWhenSeveral: true);
      expect(r.showPicker, isFalse);
      expect(r.profile, isNull);
    });
  });

  test('profile list parses the backend response', () {
    final list = ViewerProfileList.fromJson({
      'profiles': [
        {
          '_id': 'a1',
          'name': 'Noyon',
          'avatar': 'avatar_03',
          'isDefault': true,
          'preferences': {'subtitleLanguage': 'en', 'autoplayNextEpisode': false},
        },
        {'_id': 'b2', 'name': 'Kids'},
      ],
      'maxProfiles': 5,
    });
    expect(list.maxProfiles, 5);
    expect(list.profiles.first.isDefault, isTrue);
    expect(list.profiles.first.preferences.subtitleLanguage, 'en');
    expect(list.profiles.first.preferences.autoplayNextEpisode, isFalse);
    expect(list.profiles.last.avatar, 'avatar_01');
    expect(list.profiles.last.preferences.autoplayNextEpisode, isTrue);
  });

  test('12 avatars, same keys as the backend', () {
    expect(avatarKeys.length, 12);
    expect(avatarKeys.every(avatarPresets.containsKey), isTrue);
    expect(avatarKeys.first, 'avatar_01');
    expect(avatarKeys.last, 'avatar_12');
  });

  test('category is sent only when known', () {
    const withCategory = UpdateVideoStatusRequest(
      title: 'T', videoId: '1', videoType: 'movie',
      categoryId: '7', categoryName: 'Drama',
    );
    const without = UpdateVideoStatusRequest(
      title: 'T', videoId: '1', videoType: 'movie', categoryId: '',
    );
    expect(withCategory.toJson()['categoryId'], '7');
    expect(withCategory.toJson()['categoryName'], 'Drama');
    expect(without.toJson().containsKey('categoryId'), isFalse);
    expect(without.toJson().containsKey('categoryName'), isFalse);
  });
}
