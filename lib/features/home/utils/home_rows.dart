import '../../video/models/watch_history_model.dart';

/// Rows for the TV Home screen (client, Android TV V1: Favorite Channels,
/// Continue Watching, Recently Watched, Recently Added Movies / TV Shows,
/// My List).

/// Live channels the user hearted, newest first, once each.
List<WatchHistoryModel> favoriteChannels(List<WatchHistoryModel> favorites) =>
    _uniqueBy(
      favorites.where((f) => f.isLoved && f.videoType.toLowerCase() == 'live'),
      (f) => f.videoId,
    );

/// Everything watched recently (channels included), newest first, once each.
/// Series episodes are shown once per episode; that's what the user played.
List<WatchHistoryModel> recentlyWatched(
  List<WatchHistoryModel> history, {
  int limit = 20,
}) {
  final sorted = [...history]
    ..sort(
      (a, b) => (b.lastWatchedAt ?? DateTime(0)).compareTo(
        a.lastWatchedAt ?? DateTime(0),
      ),
    );
  return _uniqueBy(
    sorted,
    (h) => '${h.videoType}:${h.videoId}',
  ).take(limit).toList();
}

/// Newest first by the provider's "added" Unix time (seconds, as a string
/// for movies, an int for series). Items without a date go last.
List<T> recentlyAdded<T>(
  List<T> items,
  int? Function(T item) addedSeconds, {
  int limit = 20,
}) {
  final indexed = items.indexed.toList()
    ..sort((a, b) {
      final ta = addedSeconds(a.$2) ?? -1;
      final tb = addedSeconds(b.$2) ?? -1;
      if (ta != tb) return tb.compareTo(ta);
      return a.$1.compareTo(b.$1);
    });
  return indexed.map((e) => e.$2).take(limit).toList();
}

List<T> _uniqueBy<T>(Iterable<T> items, String Function(T) key) {
  final seen = <String>{};
  return [
    for (final item in items)
      if (seen.add(key(item))) item,
  ];
}
