import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_almightyflippa/core/services/airplay_service.dart';
import 'package:flutter_almightyflippa/core/utils/tv_device.dart';
import 'package:flutter_almightyflippa/core/common/widgets/premium_upsell_dialog.dart';
import 'package:flutter_almightyflippa/core/services/premium_service.dart';
import 'package:flutter_almightyflippa/core/common/widgets/cast_airplay_buttons.dart';
import 'package:flutter_almightyflippa/core/common/widgets/tv_focus_wrapper.dart';
import 'package:flutter_almightyflippa/core/services/cast_service.dart';
import 'package:flutter_almightyflippa/core/services/pip_service.dart';
import 'package:flutter_almightyflippa/features/downloads/widgets/download_button.dart';
import 'package:flutter_almightyflippa/features/playlist/models/server_request_model.dart';
import 'package:floating/floating.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '/core/constants/app_colors.dart';
import 'package:get/get.dart';
import '../../cast/utils/cast_names.dart';
import '../../cast/widgets/cast_section.dart';
import '../controllers/video_play_controller.dart';
import '../widgets/tv_vod_controls.dart';
import 'package:flutter_almightyflippa/core/config/app_theme.dart';

class VideoPlayScreen extends StatefulWidget {
  final int streamId;
  final ServerType type;
  final bool autoPlay;
  final String? localPath;

  /// Series only: play this episode (Continue Watching) instead of the first.
  final String? resumeEpisodeId;
  const VideoPlayScreen({
    super.key,
    required this.streamId,
    required this.type,
    this.autoPlay = true,
    this.localPath,
    this.resumeEpisodeId,
  });

  @override
  State<VideoPlayScreen> createState() => _VideoPlayScreenState();
}

class _VideoPlayScreenState extends State<VideoPlayScreen>
    with WidgetsBindingObserver {
  final controller = Get.put(VideoPlayController());
  final ScrollController _scrollController = ScrollController();

  /// TV: one focus node per season chip, so Down from the action buttons
  /// can land on the selected season (it sits on the left, outside the
  /// straight-down path from the centred buttons).
  final Map<String, FocusNode> _seasonFocusNodes = {};

  /// TV: the first episode row, so Up from it returns to the selected
  /// season instead of whichever chip happens to be nearest.
  final FocusNode _firstEpisodeNode = FocusNode(debugLabel: 'first episode');
  FocusNode _seasonNode(String key) => _seasonFocusNodes.putIfAbsent(
    key,
    () => FocusNode(debugLabel: 'season $key'),
  );
  final CastService _castService = Get.find<CastService>();

  late final PiPService _pipService;
  PiPStatus _pipStatus = PiPStatus.disabled;
  Worker? _pipArmWorker;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addObserver(this);
    _pipService = PiPService(
      onStatusChanged: (status) {
        if (mounted) setState(() => _pipStatus = status);
      },
    );
    _pipService.initialize().then((_) {
      if (!mounted) return;
      setState(() {});
      if (controller.isVideoInitialized.value) _pipService.armAutoEnter();
    });
    // Android: once there's a picture to show, let PiP start by itself when
    // the user leaves the app (Home / app switcher). Asking for PiP from the
    // lifecycle callback instead is too late on Android — the activity is
    // already paused, the request is rejected and the whole app minimizes.
    _pipArmWorker = ever(controller.isVideoInitialized, (ready) {
      if (ready) _pipService.armAutoEnter();
    });
    // Pause local playback while casting, resume when the cast ends.
    _castService.onCastStarted = () {
      if (controller.isVideoInitialized.value) controller.player.pause();
    };
    _castService.onCastStopped = () {
      if (mounted && controller.isVideoInitialized.value) {
        controller.player.play();
      }
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.initializeVideo(
        type: widget.type,
        streamId: widget.streamId,
        autoPlay: widget.autoPlay,
        localPath: widget.localPath,
        resumeEpisodeId: widget.resumeEpisodeId,
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // iOS only: Android enters PiP through the armed "leave" hint above.
    if (Platform.isIOS &&
        (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused) &&
        _pipService.isAvailable &&
        controller.isVideoInitialized.value) {
      _pipService.enable(
        videoUrl: controller.currentPlayUrl,
        positionSeconds: controller.currentPositionSeconds,
      );
    }
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      if (controller.currentType.value == ServerType.movies) {
        controller.movieCtrl.getMovies(isLoadMore: true);
      } else if (controller.currentType.value == ServerType.series) {
        controller.seriesCtrl.getSeries(isLoadMore: true);
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    for (final node in _seasonFocusNodes.values) {
      node.dispose();
    }
    _firstEpisodeNode.dispose();
    _pipArmWorker?.dispose();
    _pipService.dispose();
    _castService.onCastStarted = null;
    _castService.onCastStopped = null;
    WidgetsBinding.instance.removeObserver(this);
    Get.delete<VideoPlayController>();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The player is dark in both app themes, like every video app.
    return Theme(
      data: AppTheme.dark,
      child: Builder(builder: (context) => _buildMainContent(context)),
    );
  }

  Widget _buildWatchLaterButton() {
    return TvFocusWrapper(
      onTap: controller.toggleWatchLater,
      child: SizedBox(
        width: 72,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Obx(
              () => AnimatedOpacity(
                opacity: controller.isTogglingWatchLater.value ? 0.5 : 1.0,
                duration: const Duration(milliseconds: 150),
                child: Icon(
                  controller.isSavedForLater
                      ? Icons.bookmark
                      : Icons.bookmark_border,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            ),
            const Text(
              'Watch Later',
              style: TextStyle(color: Colors.white, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// Shown when the title's details can't be loaded, typically because the
  /// provider removed something that was saved for later.
  Widget _buildLoadFailed(BuildContext context) {
    final saved = controller.isSavedForLater;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.movie_filter_outlined,
              color: AppColors.primaryGray,
              size: 56,
            ),
            const SizedBox(height: 16),
            const Text(
              "This title couldn't be loaded",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Check your connection. If it keeps happening, your provider may have removed it.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.primaryGray, fontSize: 14),
            ),
            const SizedBox(height: 24),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                _failedAction(
                  label: 'Try again',
                  autofocus: true,
                  onTap: () => controller.initializeVideo(
                    type: widget.type,
                    streamId: widget.streamId,
                    autoPlay: widget.autoPlay,
                  ),
                ),
                if (saved)
                  _failedAction(
                    label: 'Remove from Watch Later',
                    onTap: () async {
                      await controller.toggleWatchLater();
                      if (!controller.isSavedForLater) Get.back();
                    },
                  ),
                _failedAction(label: 'Go back', onTap: Get.back),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _failedAction({
    required String label,
    required VoidCallback onTap,
    bool autofocus = false,
  }) {
    return TvFocusWrapper(
      onTap: onTap,
      autofocus: autofocus,
      borderRadius: 24,
      focusColor: Colors.white,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.red,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildMainContent(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.primaryBlack,
      body: SafeArea(
        child: Obx(() {
          if (controller.isLoading.value) {
            return const Center(
              child: SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(color: AppColors.red),
              ),
            );
          }

          if (controller.loadFailed.value) {
            return _buildLoadFailed(context);
          }

          // Access reactive data here to ensure this Obx rebuilds when lists change
          final movies = controller.movieCtrl.movies;
          final series = controller.seriesCtrl.series;
          final singleSeries = controller.seriesCtrl.singleSeries.value;
          final currentEpisode = controller.currentEpisode.value;

          return LayoutBuilder(
            builder: (context, constraints) {
              return Column(
                children: [
                  // Fixed Video Player
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      // On a TV a full-width 16:9 player fills the whole
                      // (landscape) screen and leaves the details, episodes
                      // and related titles below with zero height — still
                      // focusable, but invisible. Cap it and let the 16:9
                      // box shrink and centre instead.
                      maxHeight: TvDevice.isTv
                          ? constraints.maxHeight * 0.4
                          : constraints.maxHeight,
                    ),
                    child: Container(
                      width: TvDevice.isTv
                          ? null
                          : MediaQuery.of(context).size.width,
                      color: Colors.black,
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Obx(() {
                          if (!controller.hasStartedPlaying.value) {
                            final imageUrl =
                                controller.currentType.value ==
                                    ServerType.movies
                                ? controller
                                      .movieCtrl
                                      .movie
                                      .value
                                      ?.streamData
                                      .info
                                      .movieImage
                                : controller
                                      .seriesCtrl
                                      .singleSeries
                                      .value
                                      ?.data
                                      ?.info
                                      ?.cover;

                            return Stack(
                              children: [
                                if (imageUrl != null && imageUrl.isNotEmpty)
                                  Positioned.fill(
                                    child: Image.network(
                                      imageUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) =>
                                          const SizedBox(),
                                    ),
                                  ),
                                Positioned.fill(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.black.withOpacity(0.3),
                                          Colors.black.withOpacity(0.8),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Center(
                                  child: TvFocusWrapper(
                                    // Remote users land on Play.
                                    autofocus: TvDevice.isTv,
                                    onTap: () {
                                      if (controller.currentType.value ==
                                          ServerType.series) {
                                        controller.playFirstAvailableEpisode();
                                      } else {
                                        controller.hasStartedPlaying.value =
                                            true;
                                        controller.player.play();
                                      }
                                    },
                                    child: Container(
                                      width: 80,
                                      height: 80,
                                      decoration: const BoxDecoration(
                                        color: AppColors.red,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: 50,
                                      ),
                                    ),
                                  ),
                                ),
                                // TV: the remote's Back does this; an
                                // on-screen one is just an extra stop.
                                if (!TvDevice.isTv)
                                  Positioned(
                                    top: 10,
                                    left: 10,
                                    child: TvFocusWrapper(
                                      onTap: () => Navigator.pop(context),
                                      child: const BackButton(
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          }

                          return Stack(
                            children: [
                              MaterialVideoControlsTheme(
                                // These replace media_kit's own defaults
                                // wholesale, so the layout has to be spelled
                                // out: without margins the seek bar ran
                                // edge to edge (playhead half off-screen in
                                // portrait) and, in fullscreen, sat on the
                                // bottom edge — inside Android's gesture-
                                // navigation zone, where dragging it swiped
                                // to Home/Back instead of seeking. The
                                // container height is the touch target.
                                normal: const MaterialVideoControlsThemeData(
                                  buttonBarHeight: 48.0,
                                  controlsHoverDuration: Duration(seconds: 10),
                                  seekOnDoubleTap: true,
                                  seekOnDoubleTapBackwardDuration: Duration(
                                    seconds: 10,
                                  ),
                                  seekOnDoubleTapForwardDuration: Duration(
                                    seconds: 10,
                                  ),
                                  seekBarMargin: EdgeInsets.only(
                                    left: 16.0,
                                    right: 16.0,
                                    bottom: 6.0,
                                  ),
                                  bottomButtonBarMargin: EdgeInsets.only(
                                    left: 16.0,
                                    right: 8.0,
                                    bottom: 6.0,
                                  ),
                                  seekBarContainerHeight: 48.0,
                                  seekBarThumbSize: 16.0,
                                  seekBarHeight: 3.0,
                                ),
                                fullscreen: const MaterialVideoControlsThemeData(
                                  controlsHoverDuration: Duration(seconds: 10),
                                  seekOnDoubleTap: true,
                                  seekOnDoubleTapBackwardDuration: Duration(
                                    seconds: 10,
                                  ),
                                  seekOnDoubleTapForwardDuration: Duration(
                                    seconds: 10,
                                  ),
                                  // Well clear of the bottom gesture bar and
                                  // of the left/right edge-swipe (back)
                                  // zones.
                                  seekBarMargin: EdgeInsets.only(
                                    left: 48.0,
                                    right: 48.0,
                                    bottom: 56.0,
                                  ),
                                  bottomButtonBarMargin: EdgeInsets.only(
                                    left: 48.0,
                                    right: 40.0,
                                    bottom: 56.0,
                                  ),
                                  seekBarContainerHeight: 56.0,
                                  seekBarThumbSize: 18.0,
                                  seekBarHeight: 3.0,
                                ),
                                // On TV: our own remote-driven controls (see
                                // TvVodControls for why not media_kit's).
                                child: Video(
                                  controller: controller.videoController,
                                  controls: TvDevice.isTv
                                      ? (state) => TvVodControls(
                                          controller: controller,
                                          state: state,
                                          // Back from fullscreen ends
                                          // playback: the page shows the
                                          // poster with Play / Resume, not a
                                          // small paused box.
                                          onExitFullscreen: () {
                                            controller.player.pause();
                                            controller.hasStartedPlaying.value =
                                                false;
                                          },
                                        )
                                      : AdaptiveVideoControls,
                                  fit: BoxFit.cover,
                                  width: double.infinity,
                                  height: double.infinity,
                                ),
                              ),
                              if (!controller.isVideoInitialized.value)
                                const Positioned.fill(
                                  child: Center(
                                    child: SizedBox(
                                      width: 32,
                                      height: 32,
                                      child: CircularProgressIndicator(
                                        color: AppColors.red,
                                        strokeWidth: 3,
                                      ),
                                    ),
                                  ),
                                ),
                              if (_pipStatus != PiPStatus.enabled) ...[
                                Obx(() {
                                  if (PremiumService.to.isPremium.value)
                                    return const SizedBox.shrink();
                                  return const Positioned(
                                    bottom: 56,
                                    right: 12,
                                    child: IgnorePointer(
                                      child: Opacity(
                                        opacity: 0.5,
                                        child: Text(
                                          'LabbyTV',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                            shadows: [
                                              Shadow(
                                                color: Colors.black,
                                                blurRadius: 4,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                                if (!TvDevice.isTv)
                                  Positioned(
                                    top: 10,
                                    left: 10,
                                    child: TvFocusWrapper(
                                      onTap: () => Navigator.pop(context),
                                      child: const BackButton(
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                Positioned(
                                  top: 10,
                                  right: 10,
                                  child: Row(
                                    children: [
                                      // CastAirPlayButtons(
                                      //   currentUrl: () =>
                                      //       controller.currentPlayUrl,
                                      //   title: () => controller.title,
                                      // ),
                                      if (_pipService.isAvailable)
                                        TvFocusWrapper(
                                          // Visible to free users too;
                                          // tapping explains it's Premium.
                                          onTap: () {
                                            if (!PremiumUpsell.check(
                                              feature: 'Picture-in-Picture',
                                              trialIncluded: true,
                                            )) {
                                              return;
                                            }
                                            _pipService.enable(
                                              videoUrl:
                                                  controller.currentPlayUrl,
                                              positionSeconds: controller
                                                  .currentPositionSeconds,
                                            );
                                          },
                                          child: const Padding(
                                            padding: EdgeInsets.all(8.0),
                                            child: Icon(
                                              Icons.picture_in_picture_alt,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      TvFocusWrapper(
                                        onTap: () {
                                          _showSettingsDialog(context);
                                        },
                                        child: const Padding(
                                          padding: EdgeInsets.all(8.0),
                                          child: Icon(
                                            Icons.info_outline,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          );
                        }),
                      ),
                    ),
                  ),

                  // Scrollable Content
                  if (_pipStatus != PiPStatus.enabled)
                    Expanded(
                      child: CustomScrollView(
                        controller: _scrollController,
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    controller.title,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                        ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          controller.subTitle,
                                          style: const TextStyle(
                                            color: AppColors.primaryGray,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                      if (controller.qualityLabel != null) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.red,
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: Text(
                                            controller.qualityLabel!,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    controller.description,
                                    style: const TextStyle(
                                      color: AppColors.primaryGray,
                                      fontSize: 14,
                                      height: 1.5,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  CastSection(cast: controller.castText),
                                  if (parseCastNames(
                                    controller.castText,
                                  ).isNotEmpty)
                                    const SizedBox(height: 16),
                                  Obx(() {
                                    if (!controller.hasStartedPlaying.value) {
                                      return Center(
                                        child: TvFocusWrapper(
                                          onTap: () {
                                            if (controller.currentType.value ==
                                                ServerType.series) {
                                              controller
                                                  .playFirstAvailableEpisode();
                                            } else {
                                              controller
                                                      .hasStartedPlaying
                                                      .value =
                                                  true;
                                              controller.player.play();
                                            }
                                          },
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 32,
                                              vertical: 12,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.red,
                                              borderRadius:
                                                  BorderRadius.circular(30),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.play_arrow,
                                                  color: Colors.white,
                                                ),
                                                SizedBox(width: 8),
                                                Text(
                                                  "WATCH NOW",
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 16,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    return const SizedBox.shrink();
                                  }),
                                  const SizedBox(height: 16),
                                  Center(
                                    child: Focus(
                                      canRequestFocus: false,
                                      skipTraversal: true,
                                      onKeyEvent: _downToSeasons,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          TvFocusWrapper(
                                            onTap: () =>
                                                controller.toggleFavorite(),
                                            child: SizedBox(
                                              width: 72,
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                  Obx(
                                                    () => AnimatedOpacity(
                                                      opacity:
                                                          controller
                                                              .isTogglingFavorite
                                                              .value
                                                          ? 0.5
                                                          : 1.0,
                                                      duration: const Duration(
                                                        milliseconds: 150,
                                                      ),
                                                      child: Icon(
                                                        controller.isLoved.value
                                                            ? Icons.favorite
                                                            : Icons
                                                                  .favorite_border,
                                                        color: Colors.white,
                                                        size: 28,
                                                      ),
                                                    ),
                                                  ),
                                                  // const SizedBox(height: 4),
                                                  const Text(
                                                    "Favourite",
                                                    style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 12,
                                                    ),
                                                    textAlign: TextAlign.center,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 24),
                                          _buildWatchLaterButton(),
                                          // No downloads on TV (little storage,
                                          // nowhere to watch offline). Checked
                                          // outside the Obx: inside it, isTv
                                          // short-circuits before any Rx is
                                          // read and GetX throws "improper use".
                                          if (!TvDevice.isTv)
                                            Obx(() {
                                              if (!controller
                                                  .isVideoInitialized
                                                  .value) {
                                                return const SizedBox.shrink();
                                              }
                                              final vid =
                                                  controller.currentVideoId;
                                              final vtype =
                                                  controller.currentVideoType;
                                              final url =
                                                  controller.currentPlayUrl;
                                              if (vid == null ||
                                                  vtype == null ||
                                                  url == null) {
                                                return const SizedBox.shrink();
                                              }
                                              return Padding(
                                                padding: const EdgeInsets.only(
                                                  left: 24,
                                                ),
                                                child: SizedBox(
                                                  width: 72,
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      Center(
                                                        child: DownloadButton(
                                                          videoId: vid,
                                                          videoType: vtype,
                                                          title:
                                                              controller.title,
                                                          url: url,
                                                          ext: controller
                                                              .currentExt,
                                                          thumbnail: controller
                                                              .currentThumbnail,
                                                          iconSize: 28,
                                                        ),
                                                      ),
                                                      const Text(
                                                        'Download',
                                                        style: TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 12,
                                                        ),
                                                        textAlign:
                                                            TextAlign.center,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            }),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // Related List or Episodes
                          if (controller.currentType.value == ServerType.movies)
                            _buildMovieList(context, movies)
                          else if (controller.currentType.value ==
                              ServerType.series) ...[
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16.0,
                                  vertical: 8.0,
                                ),
                                child: Text(
                                  'Episodes',
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(
                                        color: AppColors.primaryWhite,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ),
                            ),
                            _buildSeasonSelector(context, singleSeries),
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 8),
                            ),
                            _buildEpisodeList(context, singleSeries),
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16.0,
                                  vertical: 16.0,
                                ),
                                child: Text(
                                  'Other Series',
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(
                                        color: AppColors.primaryWhite,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ),
                            ),
                            _buildSeriesList(context, series),
                          ],

                          // Loading Indicator for Pagination
                          SliverToBoxAdapter(
                            child: Obx(() {
                              final isMoreLoading =
                                  controller.currentType.value ==
                                      ServerType.movies
                                  ? controller.movieCtrl.isMoreLoading.value
                                  : controller.seriesCtrl.isMoreLoading.value;
                              if (isMoreLoading) {
                                return const Padding(
                                  padding: EdgeInsets.all(16.0),
                                  child: Center(
                                    child: CircularProgressIndicator(
                                      color: AppColors.red,
                                    ),
                                  ),
                                );
                              }
                              return const SizedBox(height: 20);
                            }),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          );
        }),
      ),
    );
  }

  Widget _buildMovieList(BuildContext context, List<dynamic> movies) {
    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        final movie = movies[index];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: TvFocusWrapper(
            onTap: () {
              controller.initializeVideo(
                type: ServerType.movies,
                streamId: movie.streamId,
              );
              _scrollController.animateTo(
                0,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeIn,
              );
            },
            child: Row(
              children: [
                Container(
                  width: 100,
                  height: 60,
                  decoration: BoxDecoration(
                    color: AppColors.containerBgColor,
                    borderRadius: BorderRadius.circular(8),
                    image: movie.streamIcon.isNotEmpty
                        ? DecorationImage(
                            image: NetworkImage(movie.streamIcon),
                            fit: BoxFit.cover,
                            onError: (_, __) {},
                          )
                        : null,
                  ),
                  child: movie.streamIcon.isEmpty
                      ? const Icon(Icons.movie, color: AppColors.iconColor)
                      : null,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        movie.name,
                        style: const TextStyle(
                          color: AppColors.primaryWhite,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Movie${movie.rating.isNotEmpty && movie.rating != '0' ? ' | ⭐ ${movie.rating}' : ''}',
                        style: const TextStyle(
                          color: AppColors.primaryGray,
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }, childCount: movies.length),
    );
  }

  Widget _buildSeriesList(BuildContext context, List<dynamic> series) {
    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        final item = series[index];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: TvFocusWrapper(
            onTap: () {
              controller.initializeVideo(
                type: ServerType.series,
                streamId: item.seriesId!,
                autoPlay: false,
              );
              _scrollController.animateTo(
                0,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeIn,
              );
            },
            child: Row(
              children: [
                Container(
                  width: 100,
                  height: 60,
                  decoration: BoxDecoration(
                    color: AppColors.containerBgColor,
                    borderRadius: BorderRadius.circular(8),
                    image: item.cover.isNotEmpty
                        ? DecorationImage(
                            image: NetworkImage(item.cover),
                            fit: BoxFit.cover,
                            onError: (_, __) {},
                          )
                        : null,
                  ),
                  child: item.cover.isEmpty
                      ? const Icon(Icons.movie, color: AppColors.iconColor)
                      : null,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name ?? "",
                        style: const TextStyle(
                          color: AppColors.primaryWhite,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Series',
                        style: TextStyle(
                          color: AppColors.primaryGray,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }, childCount: series.length),
    );
  }

  Widget _buildSeasonSelector(BuildContext context, dynamic singleSeries) {
    final episodesMap = singleSeries?.data?.episodes;
    final seasonKeys = controller.sortedSeasonKeys(
      episodesMap?.cast<String, List<dynamic>>(),
    );
    if (seasonKeys.length <= 1)
      return const SliverToBoxAdapter(child: SizedBox.shrink());

    return SliverToBoxAdapter(
      child: SizedBox(
        height: 44,
        child: Obx(() {
          final selected = controller.selectedSeason.value;
          return ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            itemCount: seasonKeys.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final seasonKey = seasonKeys[index];
              final isSelected = seasonKey == selected;
              return TvFocusWrapper(
                focusNode: TvDevice.isTv ? _seasonNode(seasonKey) : null,
                onTap: () => controller.changeSeason(seasonKey),
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.red
                        : AppColors.containerBgColor,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Season $seasonKey',
                    style: TextStyle(
                      color: isSelected ? Colors.white : AppColors.primaryGray,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            },
          );
        }),
      ),
    );
  }

  Widget _buildEpisodeList(BuildContext context, dynamic singleSeries) {
    final episodesMap = singleSeries?.data?.episodes;
    if (episodesMap == null || episodesMap.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(16.0),
          child: Text(
            "No episodes found",
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
    }

    return SliverToBoxAdapter(
      child: Obx(() {
        final seasonKeys = controller.sortedSeasonKeys(
          episodesMap.cast<String, List<dynamic>>(),
        );
        final seasonKey = controller.selectedSeason.value ?? seasonKeys.first;
        final seasonEpisodes = episodesMap[seasonKey] ?? const [];

        // A Column, not a nested ListView: the remote's Up/Down skips items
        // inside a nested scrollable, so episodes were unreachable on TV
        // (Down from the seasons jumped straight to "Other Series").
        return Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _upToSeasons,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: List.generate(seasonEpisodes.length, (index) {
              final episode = seasonEpisodes[index];

              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 8.0,
                ),
                child: Obx(() {
                  final isPlaying =
                      controller.currentEpisode.value?.id == episode.id;

                  return TvFocusWrapper(
                    focusNode: TvDevice.isTv && index == 0
                        ? _firstEpisodeNode
                        : null,
                    onTap: () {
                      controller.playEpisode(episode);
                    },
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isPlaying
                            ? AppColors.red.withOpacity(0.1)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: isPlaying
                            ? Border.all(color: AppColors.red.withOpacity(0.5))
                            : null,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 100,
                            height: 60,
                            decoration: BoxDecoration(
                              color: AppColors.containerBgColor,
                              borderRadius: BorderRadius.circular(8),
                              image:
                                  episode.info?.movieImage != null &&
                                      episode.info!.movieImage!.isNotEmpty
                                  ? DecorationImage(
                                      image: NetworkImage(
                                        episode.info!.movieImage!,
                                      ),
                                      fit: BoxFit.cover,
                                      onError: (_, __) {},
                                    )
                                  : null,
                            ),
                            child:
                                episode.info?.movieImage == null ||
                                    episode.info!.movieImage!.isEmpty
                                ? const Icon(
                                    Icons.play_circle_outline,
                                    color: AppColors.iconColor,
                                  )
                                : isPlaying
                                ? const Center(
                                    child: Icon(
                                      Icons.play_arrow,
                                      color: Colors.white,
                                      size: 30,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  episode.title ??
                                      "Episode ${episode.episodeNum}",
                                  style: TextStyle(
                                    color: isPlaying
                                        ? AppColors.red
                                        : AppColors.primaryWhite,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'S${episode.season} E${episode.episodeNum} | ${episode.info?.duration ?? ""}',
                                  style: const TextStyle(
                                    color: AppColors.primaryGray,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isPlaying)
                            const Icon(
                              Icons.equalizer,
                              color: AppColors.red,
                              size: 20,
                            ),
                        ],
                      ),
                    ),
                  );
                }),
              );
            }),
          ),
        );
      }),
    );
  }

  /// TV: Up from the first episode goes back to the selected season chip.
  KeyEventResult _upToSeasons(FocusNode node, KeyEvent event) {
    if (!TvDevice.isTv ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowUp ||
        FocusManager.instance.primaryFocus != _firstEpisodeNode) {
      return KeyEventResult.ignored;
    }
    return _focusSelectedSeason()
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// TV: Down from the Favourite / My List row goes to the selected season
  /// chip (when there are several seasons), else normal traversal.
  KeyEventResult _downToSeasons(FocusNode node, KeyEvent event) {
    if (!TvDevice.isTv ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowDown ||
        controller.currentType.value != ServerType.series) {
      return KeyEventResult.ignored;
    }
    return _focusSelectedSeason()
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// Moves focus to the selected season chip; false when there's only one
  /// season (no chips) so normal traversal applies.
  bool _focusSelectedSeason() {
    final keys = controller.sortedSeasonKeys(
      controller.seriesCtrl.singleSeries.value?.data?.episodes
          ?.cast<String, List<dynamic>>(),
    );
    if (keys.length <= 1) return false;
    final target =
        _seasonFocusNodes[controller.selectedSeason.value ?? keys.first];
    if (target == null || target.context == null) return false;
    target.requestFocus();
    Scrollable.ensureVisible(
      target.context!,
      alignment: 0.3,
      duration: const Duration(milliseconds: 200),
    );
    return true;
  }

  void _showSettingsDialog(BuildContext context) {
    final outerContext = context;
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      pageBuilder: (context, anim1, anim2) => Theme(
        // Players stay dark in both themes, and showGeneralDialog doesn't
        // carry the caller's Theme into the dialog.
        data: AppTheme.dark,
        child: Builder(
          builder: (context) {
            return Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.8,
                  decoration: BoxDecoration(
                    color: AppColors.containerBgColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Header
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: const BoxDecoration(
                          color: Color(0xFF3D3D3D),
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(12),
                            topRight: Radius.circular(12),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              "More Settings",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            TvFocusWrapper(
                              onTap: () => Navigator.pop(context),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(
                                  color: Colors.black,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Content
                      Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          children: [
                            // Quality
                            // _buildSettingRow(
                            //   label: "Quality",
                            //   value: Obx(() {
                            //     final currentTrack =
                            //         controller.currentVideoTrack.value;
                            //     if (currentTrack == null ||
                            //         currentTrack == VideoTrack.auto()) {
                            //       return const Text(
                            //         "Auto",
                            //         style: TextStyle(color: Colors.white),
                            //       );
                            //     }
                            //     return Text(
                            //       currentTrack.displayName,
                            //       style: const TextStyle(color: Colors.white),
                            //     );
                            //   }),
                            //   onTap: () {
                            //     Navigator.pop(context);
                            //     _showQualityDialog(context);
                            //   },
                            // ),
                            // const SizedBox(height: 16),
                            // Playback Speed
                            _buildSettingRow(
                              label: "Playback Speed",
                              value: Obx(() {
                                final speed = controller.playbackSpeed.value;
                                return Text(
                                  speed == 1.0 ? "1" : speed.toString(),
                                  style: const TextStyle(color: Colors.white),
                                );
                              }),
                              onTap: () {
                                Navigator.pop(context);
                                _showSpeedDialog(context);
                              },
                            ),
                            const SizedBox(height: 16),
                            // Audio Track
                            _buildSettingRow(
                              label: "Audio Track",
                              value: Obx(() {
                                final track =
                                    controller.currentAudioTrack.value;
                                return Text(
                                  track == null ? "Default" : track.displayName,
                                  style: const TextStyle(color: Colors.white),
                                );
                              }),
                              onTap: () {
                                Navigator.pop(context);
                                _showAudioTrackDialog(context);
                              },
                            ),
                            const SizedBox(height: 16),
                            // Subtitles
                            _buildSettingRow(
                              label: "Subtitles",
                              value: Obx(() {
                                final track =
                                    controller.currentSubtitleTrack.value;
                                if (!controller.isSubtitleEnabled.value ||
                                    track == null ||
                                    track == SubtitleTrack.no()) {
                                  return const Text(
                                    "Off",
                                    style: TextStyle(color: Colors.white),
                                  );
                                }
                                return Text(
                                  track.displayName,
                                  style: const TextStyle(color: Colors.white),
                                );
                              }),
                              onTap: () {
                                Navigator.pop(context);
                                _showSubtitleDialog(context);
                              },
                            ),
                            // Casting from a TV makes no sense — hide it there.
                            if (!TvDevice.isTv) ...[
                              const SizedBox(height: 16),
                              // Google Cast
                              _buildSettingRow(
                                label: "Google Cast",
                                value: Obx(
                                  () => Text(
                                    _castService.isCasting.value
                                        ? "Connected"
                                        : "Off",
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                ),
                                onTap: () {
                                  if (_castService.isCasting.value) {
                                    _castService.stopCasting();
                                    Navigator.pop(context);
                                  } else {
                                    Navigator.pop(context);
                                    _showCastPickerDialog(outerContext);
                                  }
                                },
                              ),
                            ],
                            if (Platform.isIOS) ...[
                              const SizedBox(height: 16),
                              _buildSettingRow(
                                label: "AirPlay",
                                value: const Text(
                                  "Available",
                                  style: TextStyle(color: Colors.white),
                                ),
                                onTap: () async {
                                  Navigator.pop(context);
                                  final ok = await AirPlayService.instance
                                      .showAirPlayPicker();
                                  if (!ok) {
                                    Get.snackbar(
                                      'AirPlay',
                                      'Could not open the AirPlay picker. Please try again.',
                                    );
                                  }
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSettingRow({
    required String label,
    required Widget value,
    required VoidCallback onTap,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Colors.white)),
        TvFocusWrapper(
          onTap: () => onTap(),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1E1E),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: Colors.grey[800]!),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                value,
                const SizedBox(width: 8),
                const Icon(
                  Icons.keyboard_arrow_down,
                  color: Colors.white,
                  size: 16,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // void _showQualityDialog(BuildContext context) {
  //   showGeneralDialog(
  //     context: context,
  //     barrierDismissible: true,
  //     barrierLabel: '',
  //     pageBuilder: (context, anim1, anim2) {
  //       return Center(
  //         child: Material(
  //           color: Colors.transparent,
  //           child: Container(
  //             width: MediaQuery.of(context).size.width * 0.7,
  //             constraints: BoxConstraints(
  //               maxHeight: MediaQuery.of(context).size.height * 0.6,
  //             ),
  //             decoration: BoxDecoration(
  //               color: AppColors.containerBgColor,
  //               borderRadius: BorderRadius.circular(12),
  //             ),
  //             child: Column(
  //               mainAxisSize: MainAxisSize.min,
  //               crossAxisAlignment: CrossAxisAlignment.start,
  //               children: [
  //                 const Padding(
  //                   padding: EdgeInsets.all(16.0),
  //                   child: Text(
  //                     "Quality",
  //                     style: TextStyle(
  //                       color: Colors.white,
  //                       fontSize: 18,
  //                       fontWeight: FontWeight.bold,
  //                     ),
  //                   ),
  //                 ),
  //                 Flexible(
  //                   child: Obx(() {
  //                     final tracks = controller.availableVideoTracks;
  //                     return ListView.builder(
  //                       shrinkWrap: true,
  //                       itemCount: tracks.length,
  //                       itemBuilder: (context, index) {
  //                         final track = tracks[index];
  //                         final isSelected =
  //                             controller.currentVideoTrack.value == track;

  //                         return InkWell(
  //                           onTap: () {
  //                             controller.setVideoTrack(track);
  //                             Navigator.pop(context);
  //                           },
  //                           child: Padding(
  //                             padding: const EdgeInsets.symmetric(
  //                               horizontal: 16,
  //                               vertical: 12,
  //                             ),
  //                             child: Row(
  //                               mainAxisAlignment:
  //                                   MainAxisAlignment.spaceBetween,
  //                               children: [
  //                                 Text(
  //                                   track == VideoTrack.auto()
  //                                       ? "Auto"
  //                                       : track.displayName,
  //                                   style: const TextStyle(color: Colors.white),
  //                                 ),
  //                                 Container(
  //                                   width: 18,
  //                                   height: 18,
  //                                   decoration: BoxDecoration(
  //                                     shape: BoxShape.circle,
  //                                     border: Border.all(
  //                                       color: isSelected
  //                                           ? AppColors.red
  //                                           : Colors.grey,
  //                                     ),
  //                                   ),
  //                                   child: isSelected
  //                                       ? Center(
  //                                           child: Container(
  //                                             width: 10,
  //                                             height: 10,
  //                                             decoration: const BoxDecoration(
  //                                               color: AppColors.red,
  //                                               shape: BoxShape.circle,
  //                                             ),
  //                                           ),
  //                                         )
  //                                       : null,
  //                                 ),
  //                               ],
  //                             ),
  //                           ),
  //                         );
  //                       },
  //                     );
  //                   }),
  //                 ),
  //               ],
  //             ),
  //           ),
  //         ),
  //       );
  //     },
  //   );
  // }

  void _showAudioTrackDialog(BuildContext context) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      pageBuilder: (context, anim1, anim2) => Theme(
        // Players stay dark in both themes, and showGeneralDialog doesn't
        // carry the caller's Theme into the dialog.
        data: AppTheme.dark,
        child: Builder(
          builder: (context) {
            return Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.7,
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.containerBgColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.all(16.0),
                        child: Text(
                          "Audio Track",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Flexible(
                        child: Obx(() {
                          final tracks = controller.availableAudioTracks;
                          if (tracks.isEmpty) {
                            return const Padding(
                              padding: EdgeInsets.all(16.0),
                              child: Text(
                                "No audio tracks available",
                                style: TextStyle(color: AppColors.primaryGray),
                              ),
                            );
                          }
                          return ListView.builder(
                            shrinkWrap: true,
                            itemCount: tracks.length,
                            itemBuilder: (context, index) {
                              final track = tracks[index];
                              final isSelected =
                                  controller.currentAudioTrack.value == track;

                              return InkWell(
                                onTap: () {
                                  controller.setAudioTrack(track);
                                  Navigator.pop(context);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        track.displayName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                        ),
                                      ),
                                      Container(
                                        width: 18,
                                        height: 18,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: isSelected
                                                ? AppColors.red
                                                : Colors.grey,
                                          ),
                                        ),
                                        child: isSelected
                                            ? Center(
                                                child: Container(
                                                  width: 10,
                                                  height: 10,
                                                  decoration:
                                                      const BoxDecoration(
                                                        color: AppColors.red,
                                                        shape: BoxShape.circle,
                                                      ),
                                                ),
                                              )
                                            : null,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _showSubtitleDialog(BuildContext context) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      pageBuilder: (context, anim1, anim2) => Theme(
        // Players stay dark in both themes, and showGeneralDialog doesn't
        // carry the caller's Theme into the dialog.
        data: AppTheme.dark,
        child: Builder(
          builder: (context) {
            return Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.7,
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.containerBgColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.all(16.0),
                        child: Text(
                          "Subtitles",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Flexible(
                        child: Obx(() {
                          final tracks = controller.availableSubtitleTracks;
                          if (tracks.isEmpty) {
                            return const Padding(
                              padding: EdgeInsets.all(16.0),
                              child: Text(
                                "No subtitles available",
                                style: TextStyle(color: AppColors.primaryGray),
                              ),
                            );
                          }
                          return ListView.builder(
                            shrinkWrap: true,
                            itemCount: tracks.length,
                            itemBuilder: (context, index) {
                              final track = tracks[index];
                              final isSelected =
                                  controller.isSubtitleEnabled.value
                                  ? controller.currentSubtitleTrack.value ==
                                        track
                                  : track == SubtitleTrack.no();

                              return InkWell(
                                onTap: () {
                                  controller.setSubtitleTrack(track);
                                  Navigator.pop(context);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        track.displayName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                        ),
                                      ),
                                      Container(
                                        width: 18,
                                        height: 18,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: isSelected
                                                ? AppColors.red
                                                : Colors.grey,
                                          ),
                                        ),
                                        child: isSelected
                                            ? Center(
                                                child: Container(
                                                  width: 10,
                                                  height: 10,
                                                  decoration:
                                                      const BoxDecoration(
                                                        color: AppColors.red,
                                                        shape: BoxShape.circle,
                                                      ),
                                                ),
                                              )
                                            : null,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _showCastPickerDialog(BuildContext context) {
    _castService.startScan();
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cast',
      pageBuilder: (ctx, _, _) => Theme(
        // Players stay dark in both themes, and showGeneralDialog doesn't
        // carry the caller's Theme into the dialog.
        data: AppTheme.dark,
        child: Builder(
          builder: (ctx) {
            return Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(ctx).size.width * 0.8,
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.containerBgColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: const BoxDecoration(
                          color: Color(0xFF3D3D3D),
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(12),
                            topRight: Radius.circular(12),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.cast, color: Colors.white, size: 18),
                                SizedBox(width: 8),
                                Text(
                                  "Cast to device",
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            TvFocusWrapper(
                              onTap: () => Navigator.pop(ctx),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(
                                  color: Colors.black,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: Obx(() {
                          if (_castService.isScanning.value &&
                              _castService.availableDevices.isEmpty) {
                            return const Padding(
                              padding: EdgeInsets.all(24.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: CircularProgressIndicator(
                                      color: AppColors.red,
                                      strokeWidth: 3,
                                    ),
                                  ),
                                  SizedBox(height: 16),
                                  Text(
                                    "Searching for devices...",
                                    style: TextStyle(
                                      color: AppColors.primaryGray,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          if (_castService.availableDevices.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.all(20.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.cast,
                                    color: AppColors.primaryGray,
                                    size: 36,
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    "No Chromecast devices found nearby. "
                                    "Make sure your device is on the same WiFi network.",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: AppColors.primaryGray,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  TvFocusWrapper(
                                    onTap: () => _castService.startScan(),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 24,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.red,
                                        borderRadius: BorderRadius.circular(24),
                                      ),
                                      child: const Text(
                                        "Retry",
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          return ListView.builder(
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: _castService.availableDevices.length,
                            itemBuilder: (context, index) {
                              final device =
                                  _castService.availableDevices[index];
                              return TvFocusWrapper(
                                onTap: () async {
                                  final url = controller.currentPlayUrl;
                                  if (url == null || url.isEmpty) {
                                    Get.snackbar(
                                      'Cast',
                                      'No video is currently playing.',
                                    );
                                    return;
                                  }
                                  try {
                                    await _castService.connectToDevice(
                                      device,
                                      url: url,
                                      title: controller.title,
                                      imageUrl: controller.currentThumbnail,
                                    );
                                    if (ctx.mounted) Navigator.pop(ctx);
                                  } catch (_) {
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    Get.snackbar(
                                      'Cast',
                                      'Failed to connect to ${device.name}.',
                                    );
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.tv,
                                        color: Colors.white,
                                        size: 22,
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Text(
                                          device.name,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 14,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Obx(() {
                                        if (_castService.isConnecting.value &&
                                            _castService
                                                    .connectedDevice
                                                    .value ==
                                                device) {
                                          return const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              color: AppColors.red,
                                              strokeWidth: 2,
                                            ),
                                          );
                                        }
                                        return const SizedBox.shrink();
                                      }),
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _showSpeedDialog(BuildContext context) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      pageBuilder: (context, anim1, anim2) => Theme(
        // Players stay dark in both themes, and showGeneralDialog doesn't
        // carry the caller's Theme into the dialog.
        data: AppTheme.dark,
        child: Builder(
          builder: (context) {
            return Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: MediaQuery.of(context).size.width * 0.6,
                  decoration: BoxDecoration(
                    color: AppColors.containerBgColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.all(16.0),
                        child: Text(
                          "Playback Speed",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      ListView.builder(
                        shrinkWrap: true,
                        itemCount: controller.availableSpeeds.length,
                        itemBuilder: (context, index) {
                          final speed = controller.availableSpeeds[index];
                          final isSelected =
                              controller.playbackSpeed.value == speed;

                          return TvFocusWrapper(
                            onTap: () {
                              controller.setPlaybackSpeed(speed);
                              Navigator.pop(context);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    speed == 1.0 ? "1" : speed.toString(),
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                  Container(
                                    width: 18,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: isSelected
                                            ? AppColors.red
                                            : Colors.grey,
                                      ),
                                    ),
                                    child: isSelected
                                        ? Center(
                                            child: Container(
                                              width: 10,
                                              height: 10,
                                              decoration: const BoxDecoration(
                                                color: AppColors.red,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          )
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

extension VideoTrackExtension on VideoTrack {
  String get displayName {
    if (this == VideoTrack.auto()) return "Auto";
    if (this == VideoTrack.no()) return "None";

    // If title is non-empty and seems useful, use it
    if (title == null || title!.isEmpty) return "video";
    // if (title!.isNotEmpty && title != "video") return title!;

    // Otherwise fallback to id or something descriptive
    return id.split('/').last.split('.').first;
  }
}

extension AudioTrackExtension on AudioTrack {
  String get displayName {
    if (this == AudioTrack.auto()) return "Auto";
    if (this == AudioTrack.no()) return "None";
    if (language != null && language!.isNotEmpty) return language!;
    if (title != null && title!.isNotEmpty) return title!;
    return id;
  }
}

extension SubtitleTrackExtension on SubtitleTrack {
  String get displayName {
    if (this == SubtitleTrack.no()) return "Off";
    if (this == SubtitleTrack.auto()) return "Auto";
    if (language != null && language!.isNotEmpty) return language!;
    if (title != null && title!.isNotEmpty) return title!;
    return id;
  }
}
