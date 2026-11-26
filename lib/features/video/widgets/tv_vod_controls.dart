import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../core/constants/app_colors.dart';
import '../controllers/video_play_controller.dart';
import 'track_picker_dialog.dart';

/// Remote-driven movie / series player for Android TV, passed as
/// `Video(controls:)`.
///
/// The client found the TV player "inside a small box, like a portrait phone
/// layout". On TV the embedded instance now opens media_kit's fullscreen
/// route straight away, and Back from fullscreen closes playback (the
/// details page shows Play / Resume again) instead of leaving a small box.
///
/// All input goes through one focus node, so nothing invisible can be
/// "pressed" while the overlay is hidden:
/// - Left / Right seek 10 s (held = keeps seeking), OK = play / pause.
/// - Up opens the button row (subtitles, audio, aspect ratio, previous /
///   next episode); Left / Right move along it, OK presses, Down or Back
///   leaves it.
/// - The overlay hides after [_hideAfter] while playing; any key brings it
///   back without acting on it.
class TvVodControls extends StatefulWidget {
  final VideoPlayController controller;
  final VideoState state;

  /// Called once when the viewer leaves fullscreen (Back).
  final VoidCallback? onExitFullscreen;

  const TvVodControls({
    super.key,
    required this.controller,
    required this.state,
    this.onExitFullscreen,
  });

  @override
  State<TvVodControls> createState() => _TvVodControlsState();
}

/// Picture fit, cycled by the Aspect button. Kept for the session so the
/// next title opens the way the viewer left it.
enum TvAspect {
  fit('Fit', BoxFit.contain),
  zoom('Zoom', BoxFit.cover),
  stretch('Stretch', BoxFit.fill);

  const TvAspect(this.label, this.boxFit);
  final String label;
  final BoxFit boxFit;

  TvAspect get next => values[(index + 1) % values.length];
}

enum _Action {
  playPause,
  back10,
  forward10,
  subtitles,
  audio,
  aspect,
  previous,
  next,
}

class _TvVodControlsState extends State<TvVodControls> {
  static const _hideAfter = Duration(seconds: 5);
  static const _seekStep = Duration(seconds: 10);
  static const _seekStepMedia = Duration(seconds: 30);
  static TvAspect _aspect = TvAspect.fit;

  Player get _player => widget.controller.player;

  final FocusNode _focus = FocusNode(debugLabel: 'TvVodControls');
  final List<StreamSubscription> _subs = [];
  Timer? _hideTimer;
  bool _visible = true;
  bool _fullscreen = false;

  /// Index into [_actions] while the button row has the remote; null while
  /// Left / Right seek.
  int? _selected;

  late bool _playing = _player.state.playing;
  late bool _buffering = _player.state.buffering;
  late Duration _position = _player.state.position;
  late Duration _duration = _player.state.duration;
  late Duration _buffer = _player.state.buffer;
  late int? _videoHeight = _player.state.height;

  /// Set when the stream fails to open (e.g. the provider refuses it).
  /// Without it the TV showed an endless spinner with no way to tell why.
  String? _error;

  /// Where a held Left/Right is heading. Seeking from `state.position` on
  /// every key repeat would stall: mpv hasn't reported the previous seek yet,
  /// so each repeat would jump from the same spot.
  Duration? _seekTarget;

  bool get _isSeries => widget.controller.currentEpisode.value != null;

  List<_Action> get _actions => [
    _Action.playPause,
    _Action.back10,
    _Action.forward10,
    _Action.subtitles,
    _Action.audio,
    _Action.aspect,
    if (_isSeries) _Action.previous,
    if (_isSeries) _Action.next,
  ];

  @override
  void initState() {
    super.initState();
    final s = _player.stream;
    _subs.addAll([
      s.playing.listen((v) {
        setState(() => _playing = v);
        // Paused: keep the overlay up so the viewer sees why nothing moves.
        v ? _resetHideTimer() : _show();
      }),
      s.buffering.listen((v) => setState(() => _buffering = v)),
      s.position.listen((v) {
        if (_visible) setState(() => _position = v);
        _position = v;
      }),
      s.duration.listen((v) => setState(() => _duration = v)),
      s.buffer.listen((v) {
        if (_visible) setState(() => _buffer = v);
        _buffer = v;
      }),
      s.height.listen((v) => setState(() => _videoHeight = v)),
      s.error.listen((e) {
        // mpv also reports recoverable hiccups here; only a failure to open
        // leaves nothing on screen.
        if (_player.state.duration == Duration.zero) {
          setState(() => _error = e);
          _show();
        }
      }),
      s.duration.listen((d) {
        if (d > Duration.zero && _error != null) setState(() => _error = null);
      }),
    ]);
    _resetHideTimer();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fullscreen = isFullscreen(context);
      if (_fullscreen) {
        // media_kit's fullscreen copies the embedded fit (crop); start from
        // the viewer's choice instead.
        widget.state.update(fit: _aspect.boxFit);
      } else {
        // No small box on TV: playing means fullscreen.
        enterFullscreen(context);
      }
    });
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _hideTimer?.cancel();
    _focus.dispose();
    // After the pop finishes: state changes made while the tree is being
    // torn down don't rebuild the page (the small box stayed on screen).
    final onExit = widget.onExitFullscreen;
    if (_fullscreen && onExit != null) Future(onExit);
    super.dispose();
  }

  @override
  void setState(VoidCallback fn) {
    if (mounted) super.setState(fn);
  }

  void _resetHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideAfter, () {
      if (_player.state.playing) {
        setState(() {
          _visible = false;
          _selected = null;
        });
      }
    });
  }

  void _show() {
    setState(() => _visible = true);
    _resetHideTimer();
  }

  void _seekBy(Duration offset) {
    final from = _seekTarget ?? _position;
    var to = from + offset;
    if (to < Duration.zero) to = Duration.zero;
    if (_duration > Duration.zero && to > _duration) to = _duration;
    _seekTarget = to;
    setState(() => _position = to);
    _player.seek(to);
    _show();
  }

  Future<void> _run(_Action action) async {
    final c = widget.controller;
    switch (action) {
      case _Action.playPause:
        _player.playOrPause();
      case _Action.back10:
        _seekBy(-_seekStep);
      case _Action.forward10:
        _seekBy(_seekStep);
      case _Action.subtitles:
        await showTrackPickerDialog<SubtitleTrack>(
          context: context,
          title: 'Subtitles',
          emptyText: 'No subtitles in this video',
          tracks: c.availableSubtitleTracks,
          isSelected: (t) => c.currentSubtitleTrack.value == t,
          labelFor: subtitleTrackLabel,
          onSelect: c.setSubtitleTrack,
        );
      case _Action.audio:
        await showTrackPickerDialog<AudioTrack>(
          context: context,
          title: 'Audio',
          emptyText: 'No other audio tracks',
          tracks: c.availableAudioTracks,
          isSelected: (t) => c.currentAudioTrack.value == t,
          labelFor: audioTrackLabel,
          onSelect: c.setAudioTrack,
        );
      case _Action.aspect:
        setState(() => _aspect = _aspect.next);
        widget.state.update(fit: _aspect.boxFit);
      case _Action.previous:
      case _Action.next:
        final episode = c.adjacentEpisode(action == _Action.next ? 1 : -1);
        if (episode != null) {
          setState(() => _selected = null);
          await c.playEpisode(episode);
        }
    }
    // A dialog took focus; give the remote back to the player.
    if (mounted) _focus.requestFocus();
    _show();
  }

  static bool _isSelect(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.select ||
      k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter ||
      k == LogicalKeyboardKey.gameButtonA;

  static bool _isBack(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.goBack ||
      k == LogicalKeyboardKey.escape ||
      k == LogicalKeyboardKey.browserBack;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyUpEvent) {
      if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowRight) {
        _seekTarget = null;
      }
      return KeyEventResult.ignored;
    }
    final down = event is KeyDownEvent;

    // Hidden overlay: the first press only reveals it, except the media
    // keys, which act at once like on any TV.
    final mediaKey =
        key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause ||
        key == LogicalKeyboardKey.mediaRewind ||
        key == LogicalKeyboardKey.mediaFastForward;
    if (!_visible && !mediaKey && !_isBack(key)) {
      if (down) _show();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.mediaRewind) {
      _seekBy(-_seekStepMedia);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward) {
      _seekBy(_seekStepMedia);
      return KeyEventResult.handled;
    }

    final selected = _selected;
    if (selected != null) {
      if (!down) return KeyEventResult.handled;
      final count = _actions.length;
      if (key == LogicalKeyboardKey.arrowLeft) {
        setState(() => _selected = (selected - 1).clamp(0, count - 1));
      } else if (key == LogicalKeyboardKey.arrowRight) {
        setState(() => _selected = (selected + 1).clamp(0, count - 1));
      } else if (_isSelect(key)) {
        _run(_actions[selected.clamp(0, count - 1)]);
      } else if (key == LogicalKeyboardKey.arrowDown || _isBack(key)) {
        // Back leaves the button row first, the player on the next press.
        setState(() => _selected = null);
      } else if (key == LogicalKeyboardKey.mediaPlayPause) {
        _player.playOrPause();
      }
      _show();
      return KeyEventResult.handled;
    }

    // Seeking repeats while the key is held.
    if (key == LogicalKeyboardKey.arrowLeft) {
      _seekBy(-_seekStep);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _seekBy(_seekStep);
      return KeyEventResult.handled;
    }
    // A held OK / play key must not toggle over and over.
    if (!down) {
      return _isSelect(key) || mediaKey
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.space ||
        _isSelect(key)) {
      _player.playOrPause();
      _show();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlay) {
      _player.play();
      _show();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPause) {
      _player.pause();
      _show();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      setState(() => _selected = 0);
      _show();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _show();
      return KeyEventResult.handled;
    }
    // Back: media_kit pops the fullscreen route; dispose() reports it.
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_error != null)
            Center(child: _ErrorPanel())
          else if (_buffering)
            const Center(
              child: CircularProgressIndicator(color: AppColors.red),
            ),
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: _visible ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: _buildOverlay(),
            ),
          ),
        ],
      ),
    );
  }

  String get _titleLine {
    final c = widget.controller;
    final episode = c.currentEpisode.value;
    if (episode == null) return c.title;
    final code = 'S${episode.season ?? 1} E${episode.episodeNum ?? 0}';
    final name = episode.title ?? '';
    return name.isEmpty ? code : '$code  ·  $name';
  }

  Widget _buildOverlay() {
    final total = _duration.inMilliseconds;
    final played = total > 0 ? _position.inMilliseconds / total : 0.0;
    final buffered = total > 0 ? _buffer.inMilliseconds / total : 0.0;
    final remaining = _duration - _position;
    final quality = videoQualityLabel(_videoHeight);

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(40, 28, 40, 40),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.7),
                  Colors.transparent,
                ],
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _titleLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (quality != null) _Badge(quality),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.85),
                  Colors.transparent,
                ],
              ),
            ),
            padding: const EdgeInsets.fromLTRB(40, 56, 40, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildButtonRow(),
                const SizedBox(height: 16),
                _ProgressBar(
                  played: played.clamp(0.0, 1.0),
                  buffered: buffered.clamp(0.0, 1.0),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      formatPlaybackTime(_position),
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    const Spacer(),
                    Text(
                      _duration > Duration.zero
                          ? '-${formatPlaybackTime(remaining)}'
                          : '--:--',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _selected == null
                      ? 'OK play / pause   ·   ◀ ▶ 10 s   ·   ▲ more options   ·   Back exit'
                      : '◀ ▶ choose   ·   OK select   ·   ▼ or Back close',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildButtonRow() {
    final actions = _actions;
    return Row(
      children: [
        for (var i = 0; i < actions.length; i++)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: _ControlButton(
              icon: _iconFor(actions[i]),
              label: _labelFor(actions[i]),
              focused: _selected == i,
              enabled: _isEnabled(actions[i]),
            ),
          ),
      ],
    );
  }

  bool _isEnabled(_Action action) => switch (action) {
    _Action.previous => widget.controller.adjacentEpisode(-1) != null,
    _Action.next => widget.controller.adjacentEpisode(1) != null,
    _ => true,
  };

  IconData _iconFor(_Action action) => switch (action) {
    _Action.playPause => _playing ? Icons.pause : Icons.play_arrow,
    _Action.back10 => Icons.replay_10,
    _Action.forward10 => Icons.forward_10,
    _Action.subtitles => Icons.closed_caption_outlined,
    _Action.audio => Icons.multitrack_audio,
    _Action.aspect => Icons.aspect_ratio,
    _Action.previous => Icons.skip_previous,
    _Action.next => Icons.skip_next,
  };

  String? _labelFor(_Action action) => switch (action) {
    _Action.subtitles => 'Subtitles',
    _Action.audio => 'Audio',
    _Action.aspect => _aspect.label,
    _Action.previous => 'Previous',
    _Action.next => 'Next episode',
    _ => null,
  };
}

/// SD / HD / FHD / 4K from the height of the picture actually being decoded
/// (client: show the real resolution, not what the title claims).
String? videoQualityLabel(int? height) {
  if (height == null || height <= 0) return null;
  if (height >= 2160) return '4K';
  if (height >= 1080) return 'FHD';
  if (height >= 720) return 'HD';
  return 'SD';
}

class _ControlButton extends StatelessWidget {
  final IconData icon;
  final String? label;
  final bool focused;
  final bool enabled;

  const _ControlButton({
    required this.icon,
    required this.label,
    required this.focused,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final fg = focused
        ? Colors.black
        : (enabled ? Colors.white : Colors.white38);
    return AnimatedScale(
      scale: focused ? 1.1 : 1,
      duration: const Duration(milliseconds: 120),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: label == null ? 10 : 14,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: focused ? Colors.white : Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: fg, size: 22),
            if (label != null) ...[
              const SizedBox(width: 6),
              Text(
                label!,
                style: TextStyle(
                  color: fg,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 520),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, color: AppColors.red, size: 40),
          SizedBox(height: 12),
          Text(
            "This video couldn't be played",
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Your IPTV provider may be offline or may have refused it. '
            'Press Back to return.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.white70),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  final double played;
  final double buffered;

  const _ProgressBar({required this.played, required this.buffered});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 4,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.white24),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: buffered,
              child: const ColoredBox(color: Colors.white38),
            ),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: played,
              child: const ColoredBox(color: AppColors.red),
            ),
          ],
        ),
      ),
    );
  }
}

/// `1:02:03` past an hour, otherwise `02:03`.
String formatPlaybackTime(Duration d) {
  if (d.isNegative) d = Duration.zero;
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}
