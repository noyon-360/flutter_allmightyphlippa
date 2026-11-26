import 'package:flutter_almightyflippa/core/services/parental_lock_service.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:floating/floating.dart';
import 'package:get/get.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../../core/services/airplay_service.dart';
import '../../../core/common/widgets/premium_upsell_dialog.dart';
import '../../../core/services/premium_service.dart';

import '../../../core/common/widgets/tv_focus_wrapper.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/cast_service.dart';
import '../../../core/services/pip_service.dart';
import '../../../core/utils/tv_device.dart';
import '../../epg/controllers/epg_timeline_controller.dart';
import '../../epg/widgets/epg_timeline_channel_row.dart';
import '../../epg/widgets/epg_timeline_day_nav.dart';
import '../../epg/widgets/epg_timeline_ruler.dart';
import '../../tv/controllers/live_tv_controller.dart';
import '../../tv/models/live_tv_reponse_model.dart';
import '../controllers/live_video_play_controller.dart';
import '../services/stream_failure_diagnosis.dart';
import '../widgets/live_channel_program_strip.dart';
import '../widgets/live_video_controls.dart';
import 'package:flutter_almightyflippa/core/config/app_theme.dart';

class LiveVideoPlayScreen extends StatefulWidget {
  final int streamId;
  final String channelName;
  final String channelLogo;

  /// The channel's category, when it's opened from outside the Live TV
  /// list (e.g. search). The guide below the video then shows that category
  /// instead of whatever the Live TV tab last loaded.
  final String? categoryId;

  const LiveVideoPlayScreen({
    super.key,
    required this.streamId,
    required this.channelName,
    this.channelLogo = '',
    this.categoryId,
  });

  @override
  State<LiveVideoPlayScreen> createState() => _LiveVideoPlayScreenState();
}

class _LiveVideoPlayScreenState extends State<LiveVideoPlayScreen>
    with WidgetsBindingObserver {
  // Tagged uniquely per screen instance — switching channels replaces this
  // screen with a new one of the same type, and an untagged Get.put/delete
  // pair would race: the new screen's put() overwrites the old screen's
  // registry entry before the old screen's dispose() runs, so the old
  // screen's delete() ends up tearing down the *new* screen's controller.
  final String _controllerTag = UniqueKey().toString();
  late final LiveVideoPlayController controller;
  final CastService _castService = Get.find<CastService>();
  final ScrollController _epgScrollController = ScrollController();
  bool _showBackToTop = false;

  /// TV opens live channels full screen: the embedded player with the
  /// strip under it read as "a small box" (client, Android TV V1), and Back
  /// closes the player instead of shrinking it.
  bool _isFullScreen = TvDevice.isTv;

  /// TV aspect ratio (Fit / Zoom / Stretch); kept while surfing channels.
  static BoxFit _tvFit = BoxFit.contain;

  late final PiPService _pipService;
  PiPStatus _pipStatus = PiPStatus.disabled;
  Worker? _pipArmWorker;

  @override
  void initState() {
    super.initState();
    controller = Get.put(LiveVideoPlayController(), tag: _controllerTag);
    WidgetsBinding.instance.addObserver(this);
    _epgScrollController.addListener(_onEpgScroll);
    _pipService = PiPService(
      onStatusChanged: (status) {
        if (mounted) setState(() => _pipStatus = status);
      },
    );
    _pipService.initialize().then((_) {
      if (mounted) setState(() {});
    });
    // Android: once there's a picture to show, let PiP start by itself when
    // the user leaves the app (but not when they lock the screen).
    _pipArmWorker = ever(controller.isVideoInitialized, (ready) {
      if (ready) _pipService.armAutoEnter();
    });
    // Pause local playback while casting, resume when the cast ends.
    _castService.onCastStarted = () => controller.player.pause();
    _castService.onCastStopped = () {
      if (mounted) controller.player.play();
    };
    // The EPG guide (Premium, portrait) always opens on today at the current
    // time, with the channel being watched scrolled into view.
    Get.find<EpgTimelineController>().goToToday();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _revealPlayingChannel(),
    );
    // After the first frame: it updates the shared channel list, which
    // can't change while this screen is still building.
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadChannelCategory());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.initializeLiveVideo(
        streamId: widget.streamId,
        channelName: widget.channelName,
        channelLogo: widget.channelLogo,
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // iOS only: Android enters PiP through the armed "leave" hint instead, so
    // that locking the screen doesn't trigger it.
    if (Platform.isIOS &&
        (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused) &&
        _pipService.isAvailable &&
        controller.isVideoInitialized.value) {
      // Live has no position; iOS opens the stream itself in a secondary
      // player (this screen renders through media_kit, not an AVPlayerLayer).
      _pipService.enable(videoUrl: controller.currentPlayUrl);
    }
  }

  @override
  void dispose() {
    // Safety net: if this screen is torn down while still in fullscreen
    // (e.g. the user switches channels, or backgrounds the app instead of
    // using the back gesture), the orientation lock/immersive UI must not
    // leak into the rest of the app — always restore, not just on the
    // explicit exit-fullscreen path.
    if (_isFullScreen) _restoreSystemChrome();
    _pipArmWorker?.dispose();
    _epgScrollController.dispose();
    _pipService.dispose();
    _castService.onCastStarted = null;
    _castService.onCastStopped = null;
    WidgetsBinding.instance.removeObserver(this);
    Get.delete<LiveVideoPlayController>(tag: _controllerTag);
    super.dispose();
  }

  void _enterFullScreen() {
    // A TV is always landscape; asking for an orientation there can get the
    // app letterboxed instead.
    if (!TvDevice.isTv) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    setState(() => _isFullScreen = true);
  }

  void _restoreSystemChrome() {
    // Deferred a frame: this is called from PopScope's callback while a
    // pop/back-gesture is still being handled, and issuing the orientation
    // change in that same synchronous callback raced iOS's own scene
    // transition — the OS would reject "portrait" because, for a moment,
    // the view controller it asked still reported the fullscreen
    // landscape-only mask ("UISceneErrorDomain Code=101"). Waiting for the
    // frame to finish first lets that transition settle before we ask.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Never lock a TV to portrait — Android letterboxes the whole app.
      if (!TvDevice.isTv) {
        SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      }
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.edgeToEdge,
        overlays: SystemUiOverlay.values,
      );
    });
  }

  void _exitFullScreen() {
    _restoreSystemChrome();
    if (mounted) setState(() => _isFullScreen = false);
  }

  void _toggleFullScreen() {
    if (_isFullScreen) {
      _exitFullScreen();
    } else {
      _enterFullScreen();
    }
  }

  /// Scrolls the EPG channel list so the row for the channel being watched
  /// is at the top. Row height (64) + separator (8) is fixed, so its offset
  /// is index * 72 without needing to build the rows above it.
  /// Loads the guide with the channel's own category (see [categoryId]),
  /// then scrolls to the channel. The Live TV tab shares this list, so it
  /// shows the same category afterwards.
  Future<void> _loadChannelCategory() async {
    final categoryId = widget.categoryId;
    if (categoryId == null ||
        categoryId.isEmpty ||
        // Don't pull a locked category into the guide the Live TV tab shares.
        ParentalLockService.hides(ParentalSection.live, categoryId) ||
        !Get.isRegistered<LiveTvController>()) {
      return;
    }
    final liveTvCtrl = Get.find<LiveTvController>();
    if (liveTvCtrl.selectedCategoryId.value == categoryId &&
        liveTvCtrl.liveTvList.isNotEmpty) {
      return;
    }
    await liveTvCtrl.getLiveTvList(categoryId: categoryId);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _revealPlayingChannel(),
    );
  }

  void _revealPlayingChannel() {
    if (!mounted ||
        !_epgScrollController.hasClients ||
        !Get.isRegistered<LiveTvController>()) {
      return;
    }
    final index = Get.find<LiveTvController>().liveTvList.indexWhere(
      (c) => c.streamId == widget.streamId,
    );
    if (index <= 0) return;
    final max = _epgScrollController.position.maxScrollExtent;
    _epgScrollController.jumpTo((index * 72.0).clamp(0.0, max));
  }

  void _onEpgScroll() {
    // Scroll to Top visibility
    if (_epgScrollController.offset >= 400 && !_showBackToTop) {
      setState(() {
        _showBackToTop = true;
      });
    } else if (_epgScrollController.offset < 400 && _showBackToTop) {
      setState(() {
        _showBackToTop = false;
      });
    }

    if (!Get.isRegistered<LiveTvController>()) return;
    if (_epgScrollController.position.pixels >=
        _epgScrollController.position.maxScrollExtent - 200) {
      Get.find<LiveTvController>().getLiveTvList(isLoadMore: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    // While fullscreen, the back gesture/button must exit fullscreen
    // (restoring orientation + system UI) instead of popping this screen —
    // otherwise backing out mid-fullscreen leaves the whole app stuck in a
    // locked landscape orientation with the system bars still hidden.
    return PopScope(
      canPop: !_isFullScreen || TvDevice.isTv,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isFullScreen) _exitFullScreen();
      },
      // The player is dark in both app themes, like every video app.
      child: Theme(
        data: AppTheme.dark,
        child: Builder(builder: (context) => _buildMainContent(context)),
      ),
    );
  }

  Widget _buildMainContent(BuildContext context) {
    // Android puts the whole window into picture-in-picture, so while it's
    // there draw only the video — none of the guide, strip or controls.
    if (_pipStatus == PiPStatus.enabled) return _buildPipOnlyVideo();

    return Scaffold(
      backgroundColor: AppColors.primaryBlack,
      // No app bar: back, title, captions, PiP and settings live in the
      // player overlay so the video gets that space back. The top inset is
      // still needed in portrait, where the video sits under the status bar.
      body: SafeArea(
        top: !_isFullScreen,
        bottom: false,
        // Fullscreen video on TV runs edge to edge, ignoring the overscan
        // margins TvLayout adds for the rest of the UI.
        left: !(TvDevice.isTv && _isFullScreen),
        right: !(TvDevice.isTv && _isFullScreen),
        child: Container(
          width: MediaQuery.of(context).size.width,
          color: Colors.black,
          child: Obx(() {
            final videoArea = _buildVideoArea();

            if (_isFullScreen) {
              return Center(child: videoArea);
            }

            // The prev/next program strip sits below the video, not overlaid
            // on top of it (see LiveChannelProgramStrip's doc comment) — only
            // once the stream is actually up, so it doesn't show against a
            // loading/error placeholder.
            final programStrip = controller.isVideoInitialized.value
                ? LiveChannelProgramStrip(
                    streamId: widget.streamId,
                    channelName: widget.channelName,
                  )
                : const SizedBox.shrink();

            // Fill the dead space below the video in portrait mode with a
            // scrollable EPG guide — Premium only, both to match the client's
            // ask and because each visible row fires its own EPG request
            // (see EpgTimelineCache) and there's no reason to add that
            // load for users who can't see it anyway. Kept mounted across
            // loading/error/playing so switching channels only swaps the
            // video area instead of blanking the whole page.
            final isPortrait =
                MediaQuery.of(context).orientation == Orientation.portrait;
            // In portrait, videoArea's natural 16:9 height is always well
            // under the available screen height, so it's a plain (non-flex)
            // Column child here — the EPG list's Expanded takes whatever's
            // left, same as before.
            if (isPortrait && PremiumService.to.isPremium.value) {
              return Column(
                children: [
                  videoArea,
                  programStrip,
                  Expanded(child: _buildPortraitEpgList()),
                ],
              );
            }

            // Landscape (non-fullscreen) is different: a 16:9 video at full
            // landscape *width* can want more height than a short landscape
            // *viewport* actually has once the AppBar/strip take their
            // share. A bare Column child gets unbounded height and reported
            // a real overflow instead of shrinking to fit, so this branch
            // specifically needs Flexible to cap it to what's left.
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: isPortrait
                      // Portrait: the video belongs at the top under the status
                      // bar, not floating mid-screen.
                      ? Align(alignment: Alignment.topCenter, child: videoArea)
                      : Center(child: videoArea),
                ),
                programStrip,
              ],
            );
          }),
        ),
      ),
      floatingActionButton: (_showBackToTop && !_isFullScreen)
          ? FloatingActionButton(
              onPressed: () {
                _epgScrollController.animateTo(
                  0,
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeInOut,
                );
              },
              backgroundColor: AppColors.red,
              mini: true,
              child: const Icon(Icons.arrow_upward, color: Colors.white),
            )
          : null,
    );
  }

  /// The 16:9 video slot — loading spinner, the player, or an error state,
  /// always the same size/position so switching channels (which recreates
  /// this whole screen) only swaps this area instead of blanking the page.
  Widget _buildVideoArea() {
    if (controller.isLoading.value) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: _withBackButton(
          child: const ColoredBox(
            color: Colors.black,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(color: AppColors.red),
                  SizedBox(height: 16),
                  Text(
                    'Fetching Stream...',
                    style: TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (controller.isVideoInitialized.value) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          key: ValueKey('live_video_${widget.streamId}'),
          children: [
            Video(
              controller: controller.videoController,
              controls: NoVideoControls,
              fill: Colors.black,
              fit: TvDevice.isTv ? _tvFit : BoxFit.contain,
            ),
            LiveVideoControls(
              streamId: widget.streamId,
              channelName: widget.channelName,
              controller: controller,
              isFullScreen: _isFullScreen,
              onToggleFullScreen: _toggleFullScreen,
              onBack: () => Navigator.of(context).maybePop(),
              // Settings only holds casting, which a TV has no use for.
              onSettings: TvDevice.isTv
                  ? null
                  : () => _showSettingsDialog(context),
              // The button stays visible for free users so they can find
              // the feature; tapping it explains it's Premium.
              onPictureInPicture: _pipService.isAvailable
                  ? () {
                      if (PremiumUpsell.check(
                        feature: 'Picture-in-Picture',
                        trialIncluded: true,
                      )) {
                        _pipService.enable(videoUrl: controller.currentPlayUrl);
                      }
                    }
                  : null,
              onNextChannel: () => _switchChannelBy(1),
              onPreviousChannel: () => _switchChannelBy(-1),
              channelLogo: widget.channelLogo,
              channelNumber: _channelNumber,
              fit: TvDevice.isTv ? _tvFit : null,
              onFitChanged: TvDevice.isTv
                  ? (fit) => setState(() => _tvFit = fit)
                  : null,
            ),
            Obx(() {
              if (PremiumService.to.isPremium.value) {
                return const SizedBox.shrink();
              }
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
                        shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      );
    }

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: _withBackButton(
        child: ColoredBox(
          color: Colors.black,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _failureIcon(controller.failureCause.value),
                    color: Colors.redAccent,
                    size: 40,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    controller.errorMessage.value ?? 'Failed to load stream.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                  // While the probe runs, say so — otherwise the provisional
                  // message looks like the final verdict for a few seconds.
                  if (controller.isDiagnosing.value) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Checking what went wrong…',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.primaryGray,
                        fontSize: 11,
                      ),
                    ),
                  ] else if (controller.failureDetail.value != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      controller.failureDetail.value!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.primaryGray,
                        fontSize: 11,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: () => controller.initializeLiveVideo(
                      streamId: widget.streamId,
                    ),
                    icon: const Icon(Icons.refresh, color: AppColors.red),
                    label: const Text(
                      'Try Again',
                      style: TextStyle(color: AppColors.red, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Pairs the error icon with what the probe found, so a provider outage
  /// doesn't keep showing the "no internet" glyph and send the viewer off to
  /// restart a router that was never the problem.
  IconData _failureIcon(StreamFailureCause? cause) {
    switch (cause) {
      case StreamFailureCause.noInternet:
        return Icons.signal_wifi_connected_no_internet_4_rounded;
      case StreamFailureCause.providerDown:
      case StreamFailureCause.providerUnreachable:
        return Icons.cloud_off_rounded;
      case StreamFailureCause.providerRejected:
        return Icons.lock_outline_rounded;
      case StreamFailureCause.channelNotFound:
        return Icons.tv_off_rounded;
      case StreamFailureCause.playbackFailed:
        return Icons.error_outline_rounded;
      case StreamFailureCause.unknown:
      case null:
        return Icons.signal_wifi_connected_no_internet_4_rounded;
    }
  }

  /// The loading and error states have no player overlay (and the app bar is
  /// gone), so give them their own back button — otherwise a stream that
  /// never starts would leave nothing to tap to leave the screen.
  Widget _withBackButton({required Widget child}) {
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (!TvDevice.isTv)
          const Positioned(top: 0, left: 0, child: BackButton()),
      ],
    );
  }

  /// What the Android PiP window shows: just the picture.
  Widget _buildPipOnlyVideo() {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Obx(
        () => controller.isVideoInitialized.value
            ? Center(
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Video(
                    controller: controller.videoController,
                    controls: NoVideoControls,
                    fill: Colors.black,
                  ),
                ),
              )
            : const SizedBox.expand(),
      ),
    );
  }

  /// EPG guide shown below the video in portrait mode: a shared time ruler
  /// above a vertically-scrolling grid of channel rows, each a horizontal
  /// strip of previously-aired/current/upcoming program blocks. Reuses
  /// whatever channel list is already loaded on the Live TV tab rather than
  /// re-fetching. Tapping a channel replaces this screen with a fresh
  /// player for that channel — simplest safe way to switch without having
  /// to keep this screen's AppBar/state in sync with an in-place controller
  /// swap.
  void _openChannel(LiveTvModel channel) {
    if (channel.streamId == widget.streamId) return;
    Get.off(
      () => LiveVideoPlayScreen(
        streamId: channel.streamId,
        channelName: channel.name,
        channelLogo: channel.streamIcon,
      ),
      // LiveVideoPlayScreen isn't a named route, so GetX derives the
      // route name from the widget type — every channel produces the
      // same generated name. With the default preventDuplicates:true,
      // GetX sees that name matching the current route and silently
      // no-ops the navigation, so switching to another channel from
      // within this screen never happened.
      preventDuplicates: false,
    );
  }

  int? get _channelNumber {
    if (!Get.isRegistered<LiveTvController>()) return null;
    return Get.find<LiveTvController>().liveTvList
        .firstWhereOrNull((c) => c.streamId == widget.streamId)
        ?.num;
  }

  /// Channel up/down from the remote: the next/previous channel in the
  /// list loaded on the Live TV tab, wrapping around at either end.
  void _switchChannelBy(int delta) {
    if (!Get.isRegistered<LiveTvController>()) return;
    final channels = Get.find<LiveTvController>().liveTvList;
    final index = channels.indexWhere((c) => c.streamId == widget.streamId);
    if (index < 0) return;
    _openChannel(channels[(index + delta) % channels.length]);
  }

  Widget _buildPortraitEpgList() {
    if (!Get.isRegistered<LiveTvController>()) return const SizedBox.shrink();
    final liveTvCtrl = Get.find<LiveTvController>();
    final timelineCtrl = Get.find<EpgTimelineController>();

    return Obx(() {
      final channels = liveTvCtrl.liveTvList;
      if (channels.isEmpty) return const SizedBox.shrink();

      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: EpgTimelineDayNav(timelineCtrl: timelineCtrl),
          ),
          EpgTimelineRuler(timelineCtrl: timelineCtrl),
          const Divider(color: Colors.white12, height: 1),
          Expanded(
            child: Obx(() {
              final day = timelineCtrl.selectedDate.value;
              return ListView.separated(
                controller: _epgScrollController,
                padding: const EdgeInsets.all(12),
                itemCount:
                    channels.length + (liveTvCtrl.isMoreLoading.value ? 1 : 0),
                separatorBuilder: (context, index) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  if (index >= channels.length) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: AppColors.red,
                            strokeWidth: 2,
                          ),
                        ),
                      ),
                    );
                  }

                  final channel = channels[index];
                  return EpgTimelineChannelRow(
                    streamId: channel.streamId,
                    channelName: channel.name,
                    channelLogo: channel.streamIcon,
                    day: day,
                    currentStreamId: widget.streamId,
                    onOpenChannel: (_) => _openChannel(channel),
                  );
                },
              );
            }),
          ),
        ],
      );
    });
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
                              "Settings",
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
          onTap: onTap,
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
                                      title: widget.channelName,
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
}
