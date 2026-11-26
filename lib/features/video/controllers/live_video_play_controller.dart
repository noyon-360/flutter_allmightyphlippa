import 'dart:async';
import '../utils/category_lookup.dart';
import '../../tv/controllers/live_tv_controller.dart';
import '../services/tv_video_config.dart';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../core/services/watch_history_service.dart';
import '../../epg/models/epg_program_model.dart';
import '../../epg/services/epg_timeline_cache.dart';
import '../../profile/controller/profile_controller.dart';
import '../../tv/repositories/live_tv_repo.dart';
import '../models/video_status_request_model.dart';
import '../repositories/video_status_repo.dart';
import '../services/stream_failure_diagnosis.dart';

class LiveVideoPlayController extends GetxController {
  final _liveTvRepo = Get.find<LiveTvRepo>();
  final _profileCtrl = Get.find<ProfileController>();
  final _videoStatusRepo = Get.find<VideoStatusRepo>();
  final _epgCache = Get.find<EpgTimelineCache>();

  // media_kit (like Movies/Series) rather than video_player: it can list and
  // select the subtitle and audio tracks a live stream carries.
  late final Player player;
  late final VideoController videoController;

  final isVideoInitialized = false.obs;
  final isLoading = false.obs;
  final errorMessage = Rxn<String>();

  /// What the post-failure probe established, so the UI can pick an icon and
  /// decide whether it's fair to name the provider. Null until a failure has
  /// actually been diagnosed.
  final failureCause = Rxn<StreamFailureCause>();

  /// The evidence line ("Provider returned HTTP 512") shown under the error.
  final failureDetail = Rxn<String>();

  /// True while the probe is running, so the error view can say it's still
  /// working something out rather than flashing a generic message first.
  final isDiagnosing = false.obs;

  final isPlaying = false.obs;
  final isBuffering = false.obs;

  final availableAudioTracks = <AudioTrack>[].obs;
  final currentAudioTrack = Rxn<AudioTrack>();
  final availableSubtitleTracks = <SubtitleTrack>[].obs;
  final currentSubtitleTrack = Rxn<SubtitleTrack>();

  /// Height of the picture actually being decoded, for the SD/HD/FHD/4K
  /// badge (client: real resolution, not what the channel name claims).
  final videoHeight = RxnInt();

  /// Favourite channel (heart in the TV player). Backend keeps live
  /// favourites as watch-history records with `isLoved`, like movies.
  final isFavorite = false.obs;
  final isTogglingFavorite = false.obs;

  final _subscriptions = <StreamSubscription>[];

  /// Completes the wait in [initializeLiveVideo] as soon as the stream either
  /// starts rendering or reports an error. Null when nothing is waiting.
  Completer<bool>? _startup;

  /// The URL of the stream currently being played (used for casting).
  String? _currentPlayUrl;
  String? get currentPlayUrl => _currentPlayUrl;

  // A program's position moves slowly and live sessions run long, so this can
  // be well above the 10s the Movies/Series player syncs at.
  static const _progressSyncInterval = Duration(seconds: 30);
  Timer? _progressTimer;

  /// The channel being recorded in watch history. Null until a stream has
  /// actually started, so a channel that fails to load is never recorded.
  int? _syncedStreamId;
  String _syncedChannelName = '';
  String _syncedChannelLogo = '';

  bool get isSubscribed {
    final user = _profileCtrl.userProfile.value;
    return user?.subscriptionStatus == 'active' || user?.plan == 'premium';
  }

  @override
  void onInit() {
    super.onInit();
    player = Player();
    videoController = VideoController(
      player,
      configuration: playerVideoConfiguration(),
    );

    _subscriptions.addAll([
      player.stream.playing.listen((v) => isPlaying.value = v),
      player.stream.buffering.listen((v) => isBuffering.value = v),
      player.stream.tracks.listen((tracks) {
        availableAudioTracks.assignAll(tracks.audio);
        availableSubtitleTracks.assignAll(tracks.subtitle);
      }),
      player.stream.track.listen((track) {
        currentAudioTrack.value = track.audio;
        currentSubtitleTrack.value = track.subtitle;
      }),
      // Playback has really started once a picture (or, for audio-only
      // channels, sound) is coming through — not merely when play was asked.
      player.stream.videoParams.listen((params) {
        final startup = _startup;
        if ((params.w ?? 0) > 0 && startup != null && !startup.isCompleted) {
          startup.complete(true);
        }
      }),
      player.stream.error.listen(_onPlayerError),
      player.stream.height.listen((h) => videoHeight.value = h),
    ]);
  }

  @override
  void onClose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _progressTimer?.cancel();
    _syncProgress().then((_) => _refreshWatchHistory());
    player.dispose();
    super.onClose();
  }

  // ─── Watch history ───────────────────────────────────────────────────────

  void _startProgressSync({
    required int streamId,
    required String channelName,
    required String channelLogo,
  }) {
    _syncedStreamId = streamId;
    _syncedChannelName = channelName;
    _syncedChannelLogo = channelLogo;

    // Records the visit right away; the guide usually isn't loaded yet, so
    // the first program position arrives with the next sync.
    _syncProgress().then((_) => _refreshWatchHistory());
    _epgCache.ensureLoadedAround(streamId, DateTime.now());

    _progressTimer = Timer.periodic(_progressSyncInterval, (_) {
      if (!player.state.playing || player.state.buffering) return;
      // Already-fetched days are a no-op; this picks up the next day when a
      // session runs past midnight.
      _epgCache.ensureLoadedAround(streamId, DateTime.now());
      if (_airingProgram(streamId, DateTime.now()) != null) _syncProgress();
    });
  }

  void _stopProgressSync() {
    _progressTimer?.cancel();
    _syncedStreamId = null;
  }

  EpgProgramModel? _airingProgram(int streamId, DateTime now) => _epgCache
      .peekAround(streamId, now)
      .firstWhereOrNull((program) => program.isAiringAt(now));

  /// Saves how far through the airing program the viewer is. A live stream
  /// has no position of its own, so that's what its progress means. With no
  /// guide data there's nothing to measure against, and the entry stays a
  /// plain "recently watched" marker.
  Future<void> _syncProgress() async {
    final streamId = _syncedStreamId;
    if (streamId == null) return;

    final now = DateTime.now();
    final program = _airingProgram(streamId, now);

    final result = await _videoStatusRepo.updateVideoStatus(
      UpdateVideoStatusRequest(
        title: _syncedChannelName.isNotEmpty ? _syncedChannelName : 'Live TV',
        videoId: streamId.toString(),
        videoType: 'live',
        currentTime: program?.elapsedSecondsAt(now),
        categoryId: _channelCategoryId(streamId),
        categoryName: categoryNameFor('channels', _channelCategoryId(streamId)),
        duration: program?.durationSeconds,
        thumbnail: _syncedChannelLogo.isNotEmpty ? _syncedChannelLogo : null,
      ),
    );
    result.fold(
      (fail) => debugPrint('Live watch history sync failed: ${fail.message}'),
      (_) {},
    );
  }

  void _refreshWatchHistory() {
    if (Get.isRegistered<WatchHistoryService>()) {
      Get.find<WatchHistoryService>().refreshList();
    }
  }

  /// mpv also reports problems that don't stop playback (no audio output on a
  /// simulator, an unknown option) — those must not read as "stream failed".
  bool _isBenign(String error) {
    final msg = error.toLowerCase();
    return msg.contains('audio device') ||
        msg.contains('no sound') ||
        msg.contains('property not found');
  }

  void _onPlayerError(String error) {
    debugPrint('Live player error: $error');
    if (_isBenign(error)) return;
    // Only a failure to start is surfaced; once playing, mpv reports and
    // recovers from transient hiccups on its own.
    final startup = _startup;
    if (startup != null && !startup.isCompleted) {
      // Provisional only — [_diagnoseFailure] replaces this with a verdict
      // based on what the provider actually answers.
      errorMessage.value = _friendlyError(error);
      startup.complete(false);
    }
  }

  /// Re-requests the failed URL to find out who is actually at fault, and
  /// rewrites the error copy with the answer. Never blames the provider
  /// without a response (or a verified non-response) proving it.
  Future<void> _diagnoseFailure(String playUrl) async {
    isDiagnosing.value = true;
    try {
      final diagnosis = await StreamFailureDiagnosis.diagnose(playUrl: playUrl);
      errorMessage.value = diagnosis.message;
      failureDetail.value = diagnosis.detail;
      failureCause.value = diagnosis.cause;
    } catch (e) {
      // A probe that itself fails tells us nothing — keep the provisional
      // message rather than inventing a cause.
      debugPrint('Stream diagnosis failed: $e');
    } finally {
      isDiagnosing.value = false;
    }
  }

  /// Turns a raw player/network error into something worth showing.
  String _friendlyError(String raw) {
    final msg = raw.toLowerCase();
    if (msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network')) {
      return 'No internet connection.\nPlease check your network and try again.';
    }
    if (msg.contains('404') || msg.contains('not found')) {
      return 'Channel stream not found.\nThe channel may be temporarily unavailable.';
    }
    if (msg.contains('521') ||
        msg.contains('522') ||
        msg.contains('520') ||
        msg.contains('connection refused')) {
      return 'The stream server is currently down.\nPlease try again later.';
    }
    return 'Failed to load stream.\nThe server may be temporarily unavailable.';
  }

  // ─── Tracks ──────────────────────────────────────────────────────────────

  /// Whether the stream carries real subtitle/caption tracks (beyond the
  /// built-in "off"/"auto" entries every stream reports).
  bool get hasSubtitleTracks => availableSubtitleTracks.any(
    (t) => t != SubtitleTrack.no() && t != SubtitleTrack.auto(),
  );

  /// Whether there's a real choice of audio (more than one actual track).
  bool get hasMultipleAudioTracks =>
      availableAudioTracks
          .where((t) => t != AudioTrack.no() && t != AudioTrack.auto())
          .length >
      1;

  void setSubtitleTrack(SubtitleTrack track) {
    player.setSubtitleTrack(track);
    currentSubtitleTrack.value = track;
  }

  void setAudioTrack(AudioTrack track) {
    player.setAudioTrack(track);
    currentAudioTrack.value = track;
  }

  /// The channel's category, from the channel list already loaded.
  String? _channelCategoryId(int streamId) {
    if (!Get.isRegistered<LiveTvController>()) return null;
    final id = Get.find<LiveTvController>().liveTvList
        .firstWhereOrNull((c) => c.streamId == streamId)
        ?.categoryId;
    return (id == null || id.isEmpty) ? null : id;
  }

  Future<void> loadFavorite(int streamId) async {
    final result = await _videoStatusRepo.getVideoStatus(streamId.toString());
    result.fold((_) {}, (success) => isFavorite.value = success.data.isLoved);
  }

  /// Optimistic, rolled back if the backend refuses (same as movies).
  Future<void> toggleFavorite({
    required int streamId,
    required String channelName,
    required String channelLogo,
  }) async {
    if (isTogglingFavorite.value) return;
    isTogglingFavorite.value = true;
    final newValue = !isFavorite.value;
    isFavorite.value = newValue;
    final result = await _videoStatusRepo.updateVideoStatus(
      UpdateVideoStatusRequest(
        title: channelName.isEmpty ? 'Live TV' : channelName,
        videoId: streamId.toString(),
        videoType: 'live',
        isLoved: newValue,
        categoryId: _channelCategoryId(streamId),
        categoryName: categoryNameFor('channels', _channelCategoryId(streamId)),
        thumbnail: channelLogo.isEmpty ? null : channelLogo,
      ),
    );
    result.fold((_) => isFavorite.value = !newValue, (_) {});
    isTogglingFavorite.value = false;
  }

  Future<void> initializeLiveVideo({
    required int streamId,
    String channelName = '',
    String channelLogo = '',
  }) async {
    isVideoInitialized.value = false;
    errorMessage.value = null;
    failureCause.value = null;
    failureDetail.value = null;
    isLoading.value = true;

    // Stop whatever was playing before (a retry reuses the same player).
    _stopProgressSync();
    await player.stop();

    try {
      final result = await _liveTvRepo.getSingleLiveTV(streamId: streamId);

      await result.fold(
        (fail) async {
          debugPrint('Error fetching live TV URL: ${fail.message}');
          errorMessage.value =
              'Could not reach the server.\nPlease check your connection and try again.';
        },
        (success) async {
          String playUrl = success.data.playUrl;

          if (!isSubscribed && playUrl.isNotEmpty) {
            final separator = playUrl.contains('?') ? '&' : '?';
            playUrl = '$playUrl${separator}quality=low';
            debugPrint('Non-subscribed user: requesting low quality stream');
          }

          debugPrint('Live TV Play URL: $playUrl');
          _currentPlayUrl = playUrl;

          if (playUrl.isEmpty) {
            errorMessage.value = 'Stream URL is unavailable for this channel.';
            return;
          }

          _startup = Completer<bool>();
          await player.open(Media(debugVodUrlOverride(playUrl)), play: true);
          // Captions are opt-in: start with them off even if the stream
          // flags one as default, and let the viewer turn them on.
          await player.setSubtitleTrack(SubtitleTrack.no());

          final started = await _startup!.future.timeout(
            const Duration(seconds: 25),
            onTimeout: () {
              // Audio-only channels never report a picture size; if sound is
              // flowing, that's playback too.
              final soundOnly = player.state.playing && !player.state.buffering;
              if (!soundOnly) {
                errorMessage.value ??=
                    'Failed to load stream.\nThe server may be temporarily unavailable.';
              }
              return soundOnly;
            },
          );
          _startup = null;
          if (!started) {
            await _diagnoseFailure(playUrl);
            return;
          }

          isVideoInitialized.value = true;

          _startProgressSync(
            streamId: streamId,
            channelName: channelName,
            channelLogo: channelLogo,
          );
        },
      );
    } catch (e) {
      debugPrint('Error initializing live video: $e');
      errorMessage.value = _friendlyError(e.toString());
    } finally {
      _startup = null;
      isLoading.value = false;
    }
  }
}
