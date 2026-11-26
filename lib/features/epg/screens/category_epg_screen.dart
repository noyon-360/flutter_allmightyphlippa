import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/tv_device.dart';
import '../../video/controllers/live_video_play_controller.dart';
import '../../video/widgets/live_video_controls.dart';
import '../models/epg_program_model.dart';
import '../../tv/controllers/live_tv_controller.dart';
import '../../tv/models/live_tv_reponse_model.dart';
import '../../video/screens/live_video_play_screen.dart';
import '../controllers/epg_timeline_controller.dart';
import '../services/epg_timeline_cache.dart';
import '../services/live_tv_now_playing_cache.dart';
import '../widgets/epg_timeline_channel_row.dart';
import '../widgets/epg_timeline_day_nav.dart';
import '../widgets/epg_timeline_ruler.dart';
import 'package:flutter_almightyflippa/core/config/app_palette.dart';

/// Full TV guide for the Live TV category currently selected on the Live TV
/// tab — Premium only (the tab only offers it to Premium users).
///
/// Every channel of the category is a row on one shared time axis: what's
/// airing now, what's next, and (via the day navigation) earlier and later
/// days. It reuses the channels already loaded by [LiveTvController] — same
/// list, same pagination — and the timeline widgets the live player's guide
/// uses, so the two look and behave alike. Each row loads its own programs
/// only as it scrolls into view ([EpgTimelineCache]), which keeps a large
/// category from firing hundreds of guide requests up front.
class CategoryEpgScreen extends StatefulWidget {
  /// Name of the category being shown ("All Channels" when none is selected).
  final String title;

  const CategoryEpgScreen({super.key, required this.title});

  @override
  State<CategoryEpgScreen> createState() => _CategoryEpgScreenState();
}

class _CategoryEpgScreenState extends State<CategoryEpgScreen> {
  final LiveTvController _liveTvCtrl = Get.find<LiveTvController>();
  final EpgTimelineController _timelineCtrl = Get.find<EpgTimelineController>();
  final ScrollController _listController = ScrollController();

  /// Bumped by [_refresh]; part of every row's key, so rows are rebuilt from
  /// scratch (which is what makes them fetch their programs again).
  int _generation = 0;

  // --- TV: mini player (client, Android TV V1, "EPG Mini Player") ---------
  // OK on a channel previews it here; OK again on the same channel goes full
  // screen on the *same* player, and Back returns to the guide with the
  // stream still running (a second player would restart it and use another
  // of the provider's connections).
  static const _previewTag = 'guidePreview';
  LiveVideoPlayController? _preview;
  LiveTvModel? _previewChannel;
  bool _fullscreen = false;
  BoxFit _fit = BoxFit.contain;
  FocusNode? _focusBeforeFullscreen;

  /// Programme with focus in the grid, described above it. Null while a
  /// channel cell has focus.
  EpgProgramModel? _focusedProgram;
  LiveTvModel? _focusedChannel;

  @override
  void initState() {
    super.initState();
    _listController.addListener(_onScroll);
    // Always open on today, at the current time.
    _timelineCtrl.goToToday();
    if (TvDevice.isTv) {
      _preview = Get.put(LiveVideoPlayController(), tag: _previewTag);
    }
  }

  @override
  void dispose() {
    _listController.dispose();
    if (_preview != null) {
      Get.delete<LiveVideoPlayController>(tag: _previewTag);
    }
    super.dispose();
  }

  void _onChannelSelected(LiveTvModel channel) {
    if (_preview == null) {
      _openChannel(channel);
      return;
    }
    if (_previewChannel?.streamId == channel.streamId) {
      _enterFullscreen();
    } else {
      _playPreview(channel);
    }
  }

  void _playPreview(LiveTvModel channel) {
    setState(() => _previewChannel = channel);
    _preview!.initializeLiveVideo(
      streamId: channel.streamId,
      channelName: channel.name,
      channelLogo: channel.streamIcon,
    );
  }

  void _enterFullscreen() {
    _focusBeforeFullscreen = FocusManager.instance.primaryFocus;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    setState(() => _fullscreen = true);
  }

  void _exitFullscreen() {
    setState(() => _fullscreen = false);
    final previous = _focusBeforeFullscreen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (previous != null && previous.context != null) {
        previous.requestFocus();
      }
    });
  }

  /// Channel up / down while full screen, within this category.
  void _switchPreviewBy(int delta) {
    final channels = _liveTvCtrl.liveTvList;
    final current = _previewChannel;
    if (channels.isEmpty || current == null) return;
    final index = channels.indexWhere((c) => c.streamId == current.streamId);
    if (index < 0) return;
    _playPreview(channels[(index + delta) % channels.length]);
  }

  void _onScroll() {
    if (_listController.position.pixels >=
        _listController.position.maxScrollExtent - 200) {
      _liveTvCtrl.getLiveTvList(isLoadMore: true);
    }
  }

  void _openChannel(LiveTvModel channel) {
    Get.to(
      () => LiveVideoPlayScreen(
        streamId: channel.streamId,
        channelName: channel.name,
        channelLogo: channel.streamIcon,
      ),
      // Unnamed route: GetX names it after the widget type, so with the
      // default preventDuplicates a channel opened while another live player
      // is already in the stack would be silently ignored.
      preventDuplicates: false,
    );
  }

  /// Forget every cached program and reload what's on screen.
  void _refresh() {
    Get.find<EpgTimelineCache>().clear();
    Get.find<LiveTvNowPlayingCache>().clear();
    _timelineCtrl.goToToday();
    setState(() => _generation++);
  }

  @override
  Widget build(BuildContext context) {
    final guide = _buildGuide(context);
    if (_preview == null) return guide;
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) _exitFullscreen();
      },
      child: Stack(
        children: [
          ExcludeFocus(excluding: _fullscreen, child: guide),
          if (_fullscreen && _previewChannel != null)
            // Material: the overlay sits outside the Scaffold, and text
            // without one is drawn with debug underlines.
            Positioned.fill(
              child: Material(
                color: Colors.black,
                child: _buildFullscreenPlayer(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFullscreenPlayer() {
    final channel = _previewChannel!;
    final c = _preview!;
    return ColoredBox(
      color: Colors.black,
      child: Obx(() {
        if (!c.isVideoInitialized.value) {
          return Center(
            child: c.errorMessage.value != null
                ? Text(
                    c.errorMessage.value!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  )
                : const CircularProgressIndicator(color: AppColors.red),
          );
        }
        return Stack(
          key: ValueKey('guide_fullscreen_${channel.streamId}'),
          fit: StackFit.expand,
          children: [
            Video(
              controller: c.videoController,
              controls: NoVideoControls,
              fill: Colors.black,
              fit: _fit,
            ),
            LiveVideoControls(
              streamId: channel.streamId,
              channelName: channel.name,
              channelLogo: channel.streamIcon,
              channelNumber: channel.num,
              controller: c,
              isFullScreen: true,
              onToggleFullScreen: _exitFullscreen,
              onBack: _exitFullscreen,
              onNextChannel: () => _switchPreviewBy(1),
              onPreviousChannel: () => _switchPreviewBy(-1),
              fit: _fit,
              onFitChanged: (fit) => setState(() => _fit = fit),
            ),
          ],
        );
      }),
    );
  }

  /// Top of the TV guide: the preview player and what's focused.
  Widget _buildPreviewHeader(BuildContext context) {
    final c = _preview!;
    final channel = _previewChannel;
    final program = _focusedProgram;
    final focusedChannel = _focusedChannel;
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: SizedBox(
        height: 150,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black,
                    border: Border.all(
                      color: palette.textPrimary.withValues(alpha: 0.15),
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: channel == null
                      ? Center(
                          child: Text(
                            'Press OK on a channel\nto preview it here',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        )
                      : Obx(
                          () => Stack(
                            fit: StackFit.expand,
                            children: [
                              if (c.isVideoInitialized.value)
                                Video(
                                  controller: c.videoController,
                                  controls: NoVideoControls,
                                  fill: Colors.black,
                                ),
                              if (c.isLoading.value)
                                const Center(
                                  child: CircularProgressIndicator(
                                    color: AppColors.red,
                                  ),
                                ),
                              if (c.errorMessage.value != null &&
                                  !c.isLoading.value)
                                const Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(8),
                                    child: Text(
                                      "Couldn't play this channel",
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                              Positioned(
                                left: 6,
                                bottom: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  color: Colors.black54,
                                  child: Text(
                                    channel.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    program?.title ?? focusedChannel?.name ?? widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (program != null)
                    Text(
                      '${focusedChannel?.name ?? ''}  ·  ${program.timeRange}',
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Text(
                      program == null
                          ? (focusedChannel == null
                                ? 'OK on a channel previews it · OK again for full screen'
                                : (channel?.streamId == focusedChannel.streamId
                                      ? 'Playing in the preview · OK for full screen'
                                      : 'OK to preview this channel'))
                          : (program.description.isEmpty
                                ? 'No description for this programme.'
                                : program.description),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGuide(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        // TV: the remote's Back does this (client: no on-screen back buttons).
        automaticallyImplyLeading: !TvDevice.isTv,
        leading: TvDevice.isTv
            ? null
            : BackButton(color: context.palette.textPrimary),
        titleSpacing: 0,
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: context.palette.textPrimary, fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh guide',
            icon: Icon(Icons.refresh, color: context.palette.textPrimary),
            onPressed: _refresh,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Obx(() {
          final channels = _liveTvCtrl.liveTvList;

          if (channels.isEmpty) {
            return Center(
              child: _liveTvCtrl.isLoading.value
                  ? const CircularProgressIndicator(color: AppColors.red)
                  : Text(
                      'No channels in this category.',
                      style: TextStyle(
                        color: context.palette.textPrimary.withValues(
                          alpha: 0.54,
                        ),
                      ),
                    ),
            );
          }

          return Column(
            children: [
              if (_preview != null) _buildPreviewHeader(context),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: EpgTimelineDayNav(timelineCtrl: _timelineCtrl),
              ),
              // Same left/right inset as the rows below (list padding 12 +
              // logo 96 + gap 8), so the ruler's times and "now" line sit
              // exactly above the programmes (they were 12 px off).
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: EpgTimelineRuler(
                  timelineCtrl: _timelineCtrl,
                  leadingWidth: 116,
                ),
              ),
              Divider(
                color: context.palette.textPrimary.withValues(alpha: 0.12),
                height: 1,
              ),
              Expanded(
                child: Obx(() {
                  final day = _timelineCtrl.selectedDate.value;
                  final loadingMore = _liveTvCtrl.isMoreLoading.value;
                  return ListView.separated(
                    controller: _listController,
                    padding: const EdgeInsets.all(12),
                    itemCount: channels.length + (loadingMore ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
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
                        key: ValueKey('${channel.streamId}-$_generation'),
                        streamId: channel.streamId,
                        channelName: channel.name,
                        channelLogo: channel.streamIcon,
                        day: day,
                        onOpenChannel: (_) => _onChannelSelected(channel),
                        currentStreamId: _previewChannel?.streamId,
                        autofocus: TvDevice.isTv && index == 0,
                        onFocusProgram: _preview == null
                            ? null
                            : (program) => setState(() {
                                _focusedProgram = program;
                                _focusedChannel = channel;
                              }),
                      );
                    },
                  );
                }),
              ),
            ],
          );
        }),
      ),
    );
  }
}
