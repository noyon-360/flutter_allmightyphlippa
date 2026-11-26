import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/common/widgets/tv_focus_wrapper.dart';
import '../../../core/config/app_palette.dart';
import '../../../core/services/watch_history_service.dart';
import '../../favourites/controllers/favourite_controller.dart';
import '../../favourites/screens/favourite_screen.dart';
import '../../history/screens/history_screen.dart';
import '../../history/utils/open_watch_history_item.dart';
import '../../movie/controllers/movie_controller.dart';
import '../../playlist/models/server_request_model.dart';
import '../../series/controllers/series_controller.dart';
import '../../video/models/watch_history_model.dart';
import '../../video/screens/live_video_play_screen.dart';
import '../../video/screens/video_play_screen.dart';
import '../../watch_later/controllers/watch_later_controller.dart';
import '../../watch_later/screens/watch_later_screen.dart';
import '../utils/home_rows.dart';

/// Extra Home rows on Android TV (client, Android TV V1, section 2): the
/// screen had "a significant amount of unused space". Each row hides itself
/// when it has nothing to show, so a new account doesn't get empty shelves.
class TvHomeRows extends StatefulWidget {
  /// Built where the row belongs: [TvHomeRow.favoriteChannels] above
  /// Continue Watching, the rest below it.
  final TvHomeRow row;

  const TvHomeRows({super.key, required this.row});

  @override
  State<TvHomeRows> createState() => _TvHomeRowsState();
}

enum TvHomeRow { favoriteChannels, recentlyWatched, recentlyAdded, myList }

class _TvHomeRowsState extends State<TvHomeRows> {
  // Shared by the four rows on the page; created on first use.
  static FavouriteController get _favourites =>
      Get.isRegistered<FavouriteController>(tag: 'tvHome')
      ? Get.find<FavouriteController>(tag: 'tvHome')
      : Get.put(FavouriteController(), tag: 'tvHome', permanent: true);

  // Own tag: the My List screen deletes its untagged controller on close,
  // which would empty this row.
  static WatchLaterController get _myList =>
      Get.isRegistered<WatchLaterController>(tag: 'tvHome')
      ? Get.find<WatchLaterController>(tag: 'tvHome')
      : Get.put(WatchLaterController(), tag: 'tvHome', permanent: true);

  @override
  void initState() {
    super.initState();
    // Home is rebuilt each time its tab opens; refresh what the user may
    // have changed elsewhere (a heart in the player, My List on a details
    // page) so the rows aren't stale.
    switch (widget.row) {
      case TvHomeRow.favoriteChannels:
        _favourites.getFavourites();
      case TvHomeRow.myList:
        _myList.load();
      case TvHomeRow.recentlyWatched:
      case TvHomeRow.recentlyAdded:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return switch (widget.row) {
      TvHomeRow.favoriteChannels => _favoriteChannels(context),
      TvHomeRow.recentlyWatched => _recentlyWatched(context),
      TvHomeRow.recentlyAdded => _recentlyAdded(context),
      TvHomeRow.myList => _myListRow(context),
    };
  }

  Widget _favoriteChannels(BuildContext context) {
    final controller = _favourites;
    return Obx(() {
      final channels = favoriteChannels(controller.favourites);
      if (channels.isEmpty) return const SizedBox.shrink();
      return _Shelf(
        title: 'Favorite Channels',
        onSeeAll: () => Get.to(() => const FavouriteScreen()),
        height: 120,
        children: [
          for (final c in channels)
            _ChannelTile(
              name: c.name ?? 'Channel',
              logo: c.thumbnail,
              onTap: () => Get.to(
                () => LiveVideoPlayScreen(
                  streamId: int.tryParse(c.videoId) ?? 0,
                  channelName: c.name ?? 'Live TV',
                  channelLogo: c.thumbnail,
                ),
              ),
            ),
        ],
      );
    });
  }

  Widget _recentlyWatched(BuildContext context) {
    final history = Get.find<WatchHistoryService>();
    return Obx(() {
      final items = recentlyWatched(history.watchHistory);
      if (items.isEmpty) return const SizedBox.shrink();
      return _Shelf(
        title: 'Recently Watched',
        onSeeAll: () => Get.to(() => const HistoryScreen()),
        children: [
          for (final h in items)
            _PosterTile(
              title: h.name ?? '',
              subtitle: _typeLabel(h),
              image: h.thumbnail,
              onTap: () => openWatchHistoryItem(h),
            ),
        ],
      );
    });
  }

  Widget _recentlyAdded(BuildContext context) {
    final movies = Get.find<MovieController>();
    final series = Get.find<SeriesController>();
    return Obx(() {
      final newMovies = recentlyAdded(
        movies.movies,
        (m) => int.tryParse(m.added),
      );
      final newSeries = recentlyAdded(series.series, (s) => s.lastModified);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (newMovies.isNotEmpty)
            _Shelf(
              title: 'Recently Added Movies',
              children: [
                for (final m in newMovies)
                  _PosterTile(
                    title: m.name,
                    subtitle: 'Movie',
                    image: m.streamIcon,
                    onTap: () => Get.to(
                      () => VideoPlayScreen(
                        streamId: m.streamId,
                        type: ServerType.movies,
                        autoPlay: false,
                      ),
                    ),
                  ),
              ],
            ),
          if (newSeries.isNotEmpty)
            _Shelf(
              title: 'Recently Added TV Shows',
              children: [
                for (final s in newSeries)
                  if (s.seriesId != null)
                    _PosterTile(
                      title: s.name ?? '',
                      subtitle: 'Series',
                      image: s.cover,
                      onTap: () => Get.to(
                        () => VideoPlayScreen(
                          streamId: s.seriesId!,
                          type: ServerType.series,
                          autoPlay: false,
                        ),
                      ),
                    ),
              ],
            ),
        ],
      );
    });
  }

  Widget _myListRow(BuildContext context) {
    final controller = _myList;
    return Obx(() {
      final items = controller.items;
      if (items.isEmpty) return const SizedBox.shrink();
      return _Shelf(
        title: 'My List',
        onSeeAll: () => Get.to(() => const WatchLaterScreen()),
        children: [
          for (final item in items)
            if (item.streamId != null)
              _PosterTile(
                title: item.title,
                subtitle: item.isSeries ? 'Series' : 'Movie',
                image: item.thumbnail,
                onTap: () => Get.to(
                  () => VideoPlayScreen(
                    streamId: item.streamId!,
                    type: item.serverType,
                    autoPlay: false,
                  ),
                ),
              ),
        ],
      );
    });
  }

  static String _typeLabel(WatchHistoryModel h) {
    switch (h.videoType.toLowerCase()) {
      case 'live':
        return 'Live TV';
      case 'series':
        final s = h.seasonNumber, e = h.episodeNumber;
        return s != null && e != null ? 'S$s E$e' : 'Series';
      default:
        return 'Movie';
    }
  }
}

class _Shelf extends StatelessWidget {
  final String title;
  final VoidCallback? onSeeAll;
  final double height;
  final List<Widget> children;

  const _Shelf({
    required this.title,
    required this.children,
    this.onSeeAll,
    this.height = 220,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: context.palette.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (onSeeAll != null)
                  TvFocusWrapper(
                    onTap: onSeeAll,
                    child: Text(
                      'See All',
                      style: TextStyle(
                        color: context.palette.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            // Room above and below for the focused card's lift and outline.
            height: height + 24,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}

class _PosterTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String image;
  final VoidCallback onTap;

  const _PosterTile({
    required this.title,
    required this.subtitle,
    required this.image,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TvFocusWrapper(
      onTap: onTap,
      margin: const EdgeInsets.only(right: 12),
      borderRadius: 12,
      child: SizedBox(
        width: 140,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  color: palette.surface,
                  width: double.infinity,
                  child: image.isEmpty
                      ? Icon(Icons.movie, color: palette.textSecondary)
                      : Image.network(
                          image,
                          fit: BoxFit.cover,
                          cacheWidth: 300,
                          errorBuilder: (_, _, _) =>
                              Icon(Icons.movie, color: palette.textSecondary),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              subtitle,
              style: TextStyle(color: palette.textSecondary, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChannelTile extends StatelessWidget {
  final String name;
  final String logo;
  final VoidCallback onTap;

  const _ChannelTile({
    required this.name,
    required this.logo,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TvFocusWrapper(
      onTap: onTap,
      margin: const EdgeInsets.only(right: 12),
      borderRadius: 12,
      child: SizedBox(
        width: 170,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: logo.isEmpty
                    ? Icon(Icons.live_tv, color: palette.textSecondary)
                    : Image.network(
                        logo,
                        fit: BoxFit.contain,
                        cacheWidth: 300,
                        errorBuilder: (_, _, _) =>
                            Icon(Icons.live_tv, color: palette.textSecondary),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
