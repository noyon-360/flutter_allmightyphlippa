import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/utils/tv_device.dart';
import '../../epg/services/epg_timeline_cache.dart';
import '../controllers/live_video_play_controller.dart';
import 'track_picker_dialog.dart';
import '../utils/live_now_next.dart';

/// Fully custom playback controls for the live video area. Tapping the video
/// toggles the overlay: a top row (back, channel name, captions, audio track,
/// picture-in-picture, settings) — kept here rather than in a permanent app
/// bar so the video can use the full width/height in portrait — a center
/// play/pause button, and a bottom bar with the current program's title, live
/// progress (elapsed fraction of its EPG start/end window), and a fullscreen
/// toggle. The surrounding-programs strip lives outside the player, below
/// it, as [LiveChannelProgramStrip] — see that widget's doc comment for why.
///
/// The play/pause button and the buffering spinner share one `Center()` in
/// [build] rather than each computing their own — they used to drift apart
/// (the spinner centered in the full video frame, the button centered only
/// in the space *above* the bottom bar) whenever the bottom bar had any
/// height, which is confusing since only one of them is ever showing at a
/// time. The spinner still isn't gated by [_controlsVisible]: buffering can
/// happen whether or not the user is currently looking at the controls.
class LiveVideoControls extends StatefulWidget {
  final int streamId;
  final String channelName;
  final LiveVideoPlayController controller;
  final bool isFullScreen;
  final VoidCallback onToggleFullScreen;
  final VoidCallback onBack;

  /// Null hides the settings button (on TV it only offered casting).
  final VoidCallback? onSettings;

  /// Null when picture-in-picture isn't available on this device.
  final VoidCallback? onPictureInPicture;

  /// Remote/keyboard channel switching (next / previous in the channel list).
  final VoidCallback? onNextChannel;
  final VoidCallback? onPreviousChannel;

  /// TV: channel logo / number for the info banner shown when a channel
  /// starts (client: show channel info when switching).
  final String channelLogo;
  final int? channelNumber;

  /// TV: current picture fit and how to change it (aspect ratio button).
  final BoxFit? fit;
  final ValueChanged<BoxFit>? onFitChanged;

  const LiveVideoControls({
    super.key,
    required this.streamId,
    required this.channelName,
    required this.controller,
    required this.isFullScreen,
    required this.onToggleFullScreen,
    required this.onBack,
    this.onSettings,
    this.onPictureInPicture,
    this.onNextChannel,
    this.onPreviousChannel,
    this.channelLogo = '',
    this.channelNumber,
    this.fit,
    this.onFitChanged,
  });

  @override
  State<LiveVideoControls> createState() => _LiveVideoControlsState();
}

class _LiveVideoControlsState extends State<LiveVideoControls> {
  bool _controlsVisible = true;

  /// TV: the channel banner (logo, now / next, progress, resolution) shows
  /// for a few seconds after a channel starts, separately from the controls.
  bool _bannerVisible = TvDevice.isTv;
  Timer? _bannerTimer;
  Timer? _hideTimer;
  Timer? _tickTimer;

  /// Wraps the whole video area. Holds focus while the overlay is hidden, so
  /// remote keys land here instead of on a button nobody can see.
  final FocusNode _videoFocus = FocusNode(debugLabel: 'LiveVideoControls');
  final FocusNode _playPauseFocus = FocusNode(debugLabel: 'LivePlayPause');
  Worker? _bufferingWorker;

  @override
  void initState() {
    super.initState();
    Get.find<EpgTimelineCache>().ensureLoadedAround(
      widget.streamId,
      DateTime.now(),
    );
    _resetHideTimer();
    if (TvDevice.isTv) {
      widget.controller.loadFavorite(widget.streamId);
      _bannerTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _bannerVisible = false);
      });
      // Surfing channels shouldn't open the whole control overlay; the
      // banner says what's on. OK brings the controls back.
      _controlsVisible = false;
      // Start a remote user on play/pause, with the overlay showing — or on
      // the video area while the buffering spinner stands in for the button.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Controls start hidden on TV; a hidden (excluded) button can't take
        // focus, and with nothing focused the remote did nothing at all.
        if (_controlsVisible && _playPauseFocus.context != null) {
          _playPauseFocus.requestFocus();
        } else {
          _videoFocus.requestFocus();
        }
      });
      // ...and hand focus to play/pause once buffering ends and it appears.
      _bufferingWorker = ever(widget.controller.isBuffering, (buffering) {
        if (buffering || !_controlsVisible) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _videoFocus.hasPrimaryFocus) {
            _playPauseFocus.requestFocus();
          }
        });
      });
    }
    // The progress bar and current-program title advance with the wall
    // clock even when no video/player event fires — repaint periodically
    // so they don't go stale during a long-idle live view.
    _tickTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant LiveVideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamId != widget.streamId) {
      Get.find<EpgTimelineCache>().ensureLoadedAround(
        widget.streamId,
        DateTime.now(),
      );
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _tickTimer?.cancel();
    _bannerTimer?.cancel();
    _bufferingWorker?.dispose();
    _videoFocus.dispose();
    _playPauseFocus.dispose();
    super.dispose();
  }

  void _resetHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) _hideControls();
    });
  }

  void _showControls() {
    setState(() => _controlsVisible = true);
    _resetHideTimer();
    // The overlay only becomes focusable again on the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _videoFocus.hasPrimaryFocus) {
        _playPauseFocus.requestFocus();
      }
    });
  }

  void _hideControls() {
    // Focus inside the overlay that's about to become unfocusable moves to
    // the video area itself; focus elsewhere (e.g. the program strip) stays.
    if (_videoFocus.hasFocus) _videoFocus.requestFocus();
    setState(() => _controlsVisible = false);
  }

  void _toggleControls() {
    if (_controlsVisible) {
      _hideControls();
    } else {
      _showControls();
    }
  }

  /// Remote / keyboard handling for the video area. Key events from the
  /// focused overlay button bubble up through here too.
  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    // These act straight away, overlay or not.
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      if (event is KeyDownEvent) _togglePlayPause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.channelUp ||
        key == LogicalKeyboardKey.pageUp) {
      if (event is KeyDownEvent) widget.onNextChannel?.call();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.channelDown ||
        key == LogicalKeyboardKey.pageDown) {
      if (event is KeyDownEvent) widget.onPreviousChannel?.call();
      return KeyEventResult.handled;
    }

    if (_controlsVisible) {
      _resetHideTimer();
      // OK on the video area itself (no button focused) plays/pauses.
      if (node.hasPrimaryFocus && _isSelectKey(key)) {
        if (event is KeyDownEvent) _togglePlayPause();
        return KeyEventResult.handled;
      }
      // Otherwise normal focus movement / activation.
      return KeyEventResult.ignored;
    }

    // Overlay hidden. On TV, Up/Down surf channels like a set-top box.
    if (TvDevice.isTv && key == LogicalKeyboardKey.arrowUp) {
      if (event is KeyDownEvent) widget.onPreviousChannel?.call();
      return KeyEventResult.handled;
    }
    if (TvDevice.isTv && key == LogicalKeyboardKey.arrowDown) {
      if (event is KeyDownEvent) widget.onNextChannel?.call();
      return KeyEventResult.handled;
    }
    // OK / Left / Right just bring the overlay back — never press a button
    // the viewer can't see.
    if (_isSelectKey(key) ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      if (event is KeyDownEvent) _showControls();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  static bool _isSelectKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.gameButtonA;

  void _togglePlayPause() {
    widget.controller.player.playOrPause();
    _resetHideTimer();
  }

  void _showSubtitles() {
    _resetHideTimer();
    final c = widget.controller;
    showTrackPickerDialog<SubtitleTrack>(
      context: context,
      title: 'Captions',
      emptyText: 'No captions available',
      tracks: c.availableSubtitleTracks,
      isSelected: (t) => c.currentSubtitleTrack.value == t,
      labelFor: subtitleTrackLabel,
      onSelect: c.setSubtitleTrack,
    );
  }

  static const _fits = [BoxFit.contain, BoxFit.cover, BoxFit.fill];

  String get _fitLabel => switch (widget.fit) {
    BoxFit.cover => 'Aspect: Zoom',
    BoxFit.fill => 'Aspect: Stretch',
    _ => 'Aspect: Fit',
  };

  void _cycleFit() {
    final index = _fits.indexOf(widget.fit ?? BoxFit.contain);
    widget.onFitChanged?.call(_fits[(index + 1) % _fits.length]);
    final next = _fits[(index + 1) % _fits.length];
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 1),
          content: Text(switch (next) {
            BoxFit.cover => 'Aspect ratio: Zoom',
            BoxFit.fill => 'Aspect ratio: Stretch',
            _ => 'Aspect ratio: Fit',
          }),
        ),
      );
  }

  void _showAudioTracks() {
    _resetHideTimer();
    final c = widget.controller;
    showTrackPickerDialog<AudioTrack>(
      context: context,
      title: 'Audio Track',
      emptyText: 'No audio tracks available',
      tracks: c.availableAudioTracks,
      isSelected: (t) => c.currentAudioTrack.value == t,
      labelFor: audioTrackLabel,
      onSelect: c.setAudioTrack,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;

    return Focus(
      focusNode: _videoFocus,
      onKeyEvent: _handleKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Background tap-to-toggle layer, sized to the whole video area but
          // placed *behind* everything below as a sibling — not wrapped
          // around it. Nesting a full-area GestureDetector around the
          // buttons made every button tap race the background toggle in the
          // same gesture arena, which is what made play/pause feel like it
          // "did nothing": tapping the button could also fire the toggle and
          // instantly hide the whole overlay (button included) before the
          // state change was visible. As siblings, an on-top button's own
          // GestureDetector always claims its own taps first; only taps that
          // land outside any button fall through to this layer.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleControls,
            ),
          ),
          // One Center() shared by the spinner and the button (see the class
          // doc comment) — only one of the two is ever present at a time.
          Center(
            child: Obx(
              () => controller.isBuffering.value
                  ? const IgnorePointer(
                      child: CircularProgressIndicator(color: AppColors.red),
                    )
                  : AnimatedOpacity(
                      opacity: _controlsVisible ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: IgnorePointer(
                        ignoring: !_controlsVisible,
                        child: ExcludeFocus(
                          excluding: !_controlsVisible,
                          child: Material(
                            color: Colors.black45,
                            shape: const CircleBorder(),
                            child: IconButton(
                              focusNode: _playPauseFocus,
                              focusColor: AppColors.red.withValues(alpha: 0.7),
                              iconSize: 36,
                              color: Colors.white,
                              onPressed: _togglePlayPause,
                              icon: Icon(
                                controller.isPlaying.value
                                    ? Icons.pause
                                    : Icons.play_arrow,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          AnimatedOpacity(
            opacity: _controlsVisible ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !_controlsVisible,
              child: ExcludeFocus(
                excluding: !_controlsVisible,
                child: Stack(
                  children: [
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Colors.black26),
                        child: SizedBox.expand(),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: SafeArea(bottom: false, child: _buildTopBar()),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Obx(() => _buildBottomBar()),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (TvDevice.isTv)
            Positioned(
              left: 32,
              right: 32,
              bottom: 28,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _bannerVisible && !_controlsVisible ? 1 : 0,
                  duration: const Duration(milliseconds: 250),
                  child: _ChannelInfoBanner(
                    streamId: widget.streamId,
                    channelName: widget.channelName,
                    channelLogo: widget.channelLogo,
                    channelNumber: widget.channelNumber,
                    controller: widget.controller,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _topIcon(IconData icon, VoidCallback onPressed, {String? tooltip}) {
    return IconButton(
      tooltip: tooltip,
      // Only shown after remote/keyboard input, never on touch.
      focusColor: Colors.white30,
      visualDensity: VisualDensity.compact,
      iconSize: 24,
      color: Colors.white,
      onPressed: () {
        _resetHideTimer();
        onPressed();
      },
      icon: Icon(icon),
    );
  }

  Widget _buildTopBar() {
    final c = widget.controller;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black.withValues(alpha: 0.75), Colors.transparent],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
      child: Row(
        children: [
          // TV: the remote's Back does this (client: no on-screen back).
          if (!TvDevice.isTv)
            _topIcon(Icons.adaptive.arrow_back, widget.onBack, tooltip: 'Back')
          else
            const SizedBox(width: 16),
          Expanded(
            child: Text(
              widget.channelName,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Only offered when the stream actually carries the tracks.
          Obx(() {
            final showCaptions = c.hasSubtitleTracks;
            final showAudio = c.hasMultipleAudioTracks;
            final captionsOn =
                c.currentSubtitleTrack.value != null &&
                c.currentSubtitleTrack.value != SubtitleTrack.no();
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showCaptions)
                  _topIcon(
                    captionsOn
                        ? Icons.closed_caption
                        : Icons.closed_caption_off,
                    _showSubtitles,
                    tooltip: 'Captions',
                  ),
                if (showAudio)
                  _topIcon(
                    Icons.audiotrack,
                    _showAudioTracks,
                    tooltip: 'Audio',
                  ),
              ],
            );
          }),
          if (TvDevice.isTv)
            Obx(
              () => _topIcon(
                c.isFavorite.value ? Icons.favorite : Icons.favorite_border,
                () => c.toggleFavorite(
                  streamId: widget.streamId,
                  channelName: widget.channelName,
                  channelLogo: widget.channelLogo,
                ),
                tooltip: c.isFavorite.value
                    ? 'Remove from favourites'
                    : 'Add to favourites',
              ),
            ),
          if (widget.onFitChanged != null)
            _topIcon(Icons.aspect_ratio, _cycleFit, tooltip: _fitLabel),
          if (widget.onPictureInPicture != null)
            _topIcon(
              Icons.picture_in_picture_alt,
              widget.onPictureInPicture!,
              tooltip: 'Picture in picture',
            ),
          if (widget.onSettings != null)
            _topIcon(Icons.settings, widget.onSettings!, tooltip: 'Settings'),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final cache = Get.find<EpgTimelineCache>();
    final now = DateTime.now();
    final programs = cache.peekAround(widget.streamId, now);

    final current = programs.firstWhereOrNull(
      (p) => p.startTime.isBefore(now) && p.endTime.isAfter(now),
    );

    final totalSeconds = current == null
        ? 0
        : current.endTime.difference(current.startTime).inSeconds;
    final elapsedFraction = (current == null || totalSeconds <= 0)
        ? 0.0
        : (now.difference(current.startTime).inSeconds / totalSeconds).clamp(
            0.0,
            1.0,
          );

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black.withValues(alpha: 0.85), Colors.transparent],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 28, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.red,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: const Text(
                  'LIVE',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  current?.title ?? widget.channelName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (current != null)
                Text(
                  current.timeRange,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              // TV is always full screen; Back closes the player.
              if (!TvDevice.isTv)
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  focusColor: Colors.white30,
                  iconSize: 22,
                  color: Colors.white,
                  onPressed: () {
                    _resetHideTimer();
                    widget.onToggleFullScreen();
                  },
                  icon: Icon(
                    widget.isFullScreen
                        ? Icons.fullscreen_exit
                        : Icons.fullscreen,
                  ),
                ),
            ],
          ),
          if (current != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: elapsedFraction,
                minHeight: 3,
                backgroundColor: Colors.white24,
                valueColor: const AlwaysStoppedAnimation(AppColors.red),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// TV channel banner: logo, number, name, what's on now (time, progress,
/// description), what's next and the picture's real resolution (client,
/// Android TV V1, section 3).
class _ChannelInfoBanner extends StatelessWidget {
  final int streamId;
  final String channelName;
  final String channelLogo;
  final int? channelNumber;
  final LiveVideoPlayController controller;

  const _ChannelInfoBanner({
    required this.streamId,
    required this.channelName,
    required this.channelLogo,
    required this.channelNumber,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final cache = Get.find<EpgTimelineCache>();
    return Obx(() {
      final now = DateTime.now();
      final programs = cache.peekAround(streamId, now);
      final nowNext = liveNowNext(programs, now);
      final current = nowNext.current;
      final next = nowNext.next;
      final quality = liveQualityLabel(controller.videoHeight.value);
      final favorite = controller.isFavorite.value;

      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 96,
              height: 60,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(8),
              ),
              child: channelLogo.isEmpty
                  ? const Icon(Icons.live_tv, color: Colors.white54)
                  : Image.network(
                      channelLogo,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.live_tv, color: Colors.white54),
                    ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (channelNumber != null && channelNumber! > 0) ...[
                        Text(
                          '$channelNumber',
                          style: const TextStyle(
                            color: AppColors.red,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          channelName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (favorite) ...[
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.favorite,
                          color: AppColors.red,
                          size: 15,
                        ),
                      ],
                      const Spacer(),
                      if (quality != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white70),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            quality,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    current?.title ?? 'No programme information',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (current != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          current.timeRange,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: liveProgress(current, now),
                              minHeight: 4,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation(
                                AppColors.red,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (current.description.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        current.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                  if (next != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Next  ${next.timeRange}  ${next.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    });
  }
}
