import 'package:flutter_almightyflippa/features/home/utils/home_rows.dart';
import 'package:flutter_almightyflippa/features/video/models/watch_history_model.dart';
import 'package:flutter_test/flutter_test.dart';

WatchHistoryModel item(
  String id,
  String type, {
  bool loved = false,
  DateTime? at,
}) => WatchHistoryModel.fromJson({
  '_id': 'r$id$type',
  'userId': 'u',
  'videoId': id,
  'videoType': type,
  'title': 'T$id',
  'isLoved': loved,
  if (at != null) 'lastWatchedAt': at.toIso8601String(),
});

void main() {
  test('favourite channels: live and loved only, once each', () {
    final list = [
      item('1', 'live', loved: true),
      item('2', 'movie', loved: true),
      item('1', 'live', loved: true),
      item('3', 'LIVE', loved: true),
      item('4', 'live'),
    ];
    expect(favoriteChannels(list).map((e) => e.videoId), ['1', '3']);
  });

  test('recently watched: newest first, duplicates removed, limited', () {
    final list = [
      item('1', 'movie', at: DateTime(2026, 1, 1)),
      item('2', 'live', at: DateTime(2026, 3, 1)),
      item('1', 'movie', at: DateTime(2025, 1, 1)),
      item('3', 'series', at: DateTime(2026, 2, 1)),
    ];
    expect(recentlyWatched(list).map((e) => e.videoId), ['2', '3', '1']);
    expect(recentlyWatched(list, limit: 1).single.videoId, '2');
  });

  test('recently added: newest first, undated last, stable', () {
    final items = [('a', 100), ('b', null), ('c', 300), ('d', 300)];
    final sorted = recentlyAdded<(String, int?)>(items, (i) => i.$2);
    expect(sorted.map((i) => i.$1), ['c', 'd', 'a', 'b']);
  });
}
