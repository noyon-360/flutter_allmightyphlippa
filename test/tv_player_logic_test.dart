import 'package:flutter_almightyflippa/features/video/utils/episode_order.dart';
import 'package:flutter_almightyflippa/features/video/widgets/tv_vod_controls.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('episode order (TV Previous / Next)', () {
    final seasons = {
      '2': ['s2e1', 's2e2'],
      '1': ['s1e1', 's1e2'],
    };
    final ordered = flattenSeasons(seasons, ['1', '2']);

    test('flattens seasons in the given order', () {
      expect(ordered, ['s1e1', 's1e2', 's2e1', 's2e2']);
    });

    test('next crosses into the next season', () {
      expect(adjacentItem(ordered, (e) => e == 's1e2', 1), 's2e1');
    });

    test('no wrap-around at either end', () {
      expect(adjacentItem(ordered, (e) => e == 's1e1', -1), isNull);
      expect(adjacentItem(ordered, (e) => e == 's2e2', 1), isNull);
    });

    test('unknown current item gives nothing', () {
      expect(adjacentItem(ordered, (e) => e == 'x', 1), isNull);
    });

    test('missing season map is empty', () {
      expect(flattenSeasons<String>(null, ['1']), isEmpty);
    });
  });

  group('resolution badge from decoded height', () {
    test('labels', () {
      expect(videoQualityLabel(null), isNull);
      expect(videoQualityLabel(0), isNull);
      expect(videoQualityLabel(480), 'SD');
      expect(videoQualityLabel(720), 'HD');
      expect(videoQualityLabel(1080), 'FHD');
      expect(videoQualityLabel(2160), '4K');
    });
  });

  test('aspect button cycles Fit → Zoom → Stretch → Fit', () {
    expect(TvAspect.fit.next, TvAspect.zoom);
    expect(TvAspect.zoom.next, TvAspect.stretch);
    expect(TvAspect.stretch.next, TvAspect.fit);
  });
}
