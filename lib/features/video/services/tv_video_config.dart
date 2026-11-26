import 'package:flutter/foundation.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../core/utils/tv_device.dart';

/// Video output for the players.
///
/// Real Android TV boxes (client: jitter on two Onn boxes): media_kit's
/// default is `hwdec=auto-safe` + `vo=gpu`, which on Android decodes in
/// MediaCodec, copies every frame back to the CPU and draws it again with
/// OpenGL. That copy is what low-end TV chips can't keep up with at
/// 1080p / 4K. `vo=mediacodec_embed` + `hwdec=mediacodec` hands frames
/// straight to the display surface (zero-copy), the path TV players use.
/// Subtitles still show: media_kit draws them in Flutter, not through mpv.
///
/// Phones and emulators keep media_kit's defaults (emulators force software
/// decoding anyway).
VideoControllerConfiguration playerVideoConfiguration() {
  if (TvDevice.isTv && !TvDevice.isEmulator) {
    return const VideoControllerConfiguration(
      vo: 'mediacodec_embed',
      hwdec: 'mediacodec',
    );
  }
  return const VideoControllerConfiguration();
}

/// Debug builds only: `--dart-define=LABBY_TEST_VOD_URL=<url>` plays that
/// video instead of the provider's, so the TV player can be tested on an
/// emulator when the provider refuses streams. Ignored in release.
String debugVodUrlOverride(String url) {
  const testUrl = String.fromEnvironment('LABBY_TEST_VOD_URL');
  if (kDebugMode && testUrl.isNotEmpty) {
    debugPrint('Debug test video instead of the provider URL: $testUrl');
    return testUrl;
  }
  return url;
}
