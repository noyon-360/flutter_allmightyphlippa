class ApiConstants {
  /// [Base Configuration]
  // static const String baseDomain = 'http://192.168.0.109:5001'; // Noyon Office

  static const String _productionDomain = 'https://api.labbytv.com';

  /// PRODUCTION. Debug builds can point at a local backend with
  /// `--dart-define=LABBY_API_BASE=http://10.0.2.2:5099` (emulator → this
  /// computer); release builds always use production.
  static const String baseDomain = bool.fromEnvironment('dart.vm.product')
      ? _productionDomain
      : String.fromEnvironment(
          'LABBY_API_BASE',
          defaultValue: _productionDomain,
        );

  static const String baseUrl = '$baseDomain/api/v1';

  /// Dynamically generated WebSocket URL based on baseDomain
  static String get webSocketUrl {
    if (baseDomain.startsWith('https://')) {
      return baseDomain.replaceFirst('https://', 'wss://');
    } else if (baseDomain.startsWith('http://')) {
      return baseDomain.replaceFirst('http://', 'ws://');
    }
    // Fallback for unexpected cases (e.g., no scheme)
    return 'ws://$baseDomain';
  }

  /// [Headers]
  static Map<String, String> get defaultHeaders => {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  static Map<String, String> authHeaders(String token) => {
    ...defaultHeaders,
    'Authorization': 'Bearer $token',
  };

  static Map<String, String> get multipartHeaders => {
    'Accept': 'application/json',
    // Content-Type will be set automatically for multipart
  };

  /// [Endpoint Groups
  static AuthEndpoints get auth => AuthEndpoints();
  static UserEndpoints get user => UserEndpoints();
  static PlaylistEndpoints get playlist => PlaylistEndpoints();

  static ServerEndpoints get server => ServerEndpoints();

  static VideoEndpoints get video => VideoEndpoints();
  static WatchLaterEndpoints get watchLater => WatchLaterEndpoints();
  static ViewerProfileEndpoints get viewerProfiles => ViewerProfileEndpoints();

  static PaymentEndpoints get payment => PaymentEndpoints();
  static GenreEndpoints get genre => GenreEndpoints();
  static EpgEndpoints get epg => EpgEndpoints();
  static AnnouncementEndpoints get announcement => AnnouncementEndpoints();
  static CastEndpoints get cast => CastEndpoints();
}

/// [Authentication Endpoints]
class AuthEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/auth';

  final String login = '$_base/login';
  final String register = '$_base/register';

  // Forgot password: /forget emails an OTP, /reset-password takes
  // {email, otp, password}. The backend's /verify route is not part of this
  // flow (it checks different fields than /forget writes).
  final String forgetPassSendOtp = '$_base/forget';
  final String resetPass = '$_base/reset-password';

  final String changePassword = '$_base/change-password';

  final String refreshToken = '$_base/refresh-token';

  // Sign in on a TV with a phone (docs/backend_tv_login.md).
  final String tvCode = '$_base/tv/code';
  final String tvPoll = '$_base/tv/poll';
  final String tvApprove = '$_base/tv/approve';

  // final String logout = '$_base/logout';
}

class UserEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/user';

  final String profile = '$_base/profile';
  final String deleteAccount = '$_base/delete-account';
  final String registerFcmToken = '$_base/fcm-token';
  final String removeFcmToken = '$_base/fcm-token';
  // Parental lock "Forgot PIN": {password} → {valid}. Answers 200 even for a
  // wrong password, because a 401 would make ApiClient log the user out.
  final String verifyPassword = '$_base/verify-password';
}

class PlaylistEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/playlist';

  final String addPlaylist = '$_base/add-playlist';
  final String getPlaylist = '$_base/get-playlist';
  String deletePlaylist(String id) => '$_base/delete-playlist/$id';
  String updatePlaylist(String id) => '$_base/update-playlist/$id';
}

class ServerEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/server';

  final String connectTv = '$_base/connect-tv';
  final String getPlayUrl = '$_base/get-play-url';
}

class VideoEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/watch-history';

  final String updateVideoStatus = '$_base/update';
  final String getWatchHistory = '$_base/history';
  final String getVideoStatus = '$_base/status';
  final String getFavorites = '$_base/favorites';
}

/// Viewer profiles ("Who's Watching"); not `UserEndpoints.profile`, which
/// is the account's own details.
class ViewerProfileEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/profiles';

  final String list = _base;
  final String create = _base;
  String byId(String id) => '$_base/$id';
}

class WatchLaterEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/watch-later';

  final String list = _base;
  final String add = _base;
  final String status = '$_base/status';
  String remove(String id) => '$_base/$id';
}

class PaymentEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/payment';

  final String getMySubscription = '$_base/my-subscription';
  final String getSubscriptionHistory = '$_base/subscription-history';
  final String verifyApplePurchase = '$_base/verify-apple-purchase';
  final String verifyGooglePurchase = '$_base/verify-google-purchase';
}

class GenreEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/category';

  final String getCategories = _base;

  String getCategoriesByType(String id) => '$_base/$id';
}

class CastEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/cast';

  final String photos = '$_base/photos';
}

class AnnouncementEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/announcement';

  final String active = _base;
}

class EpgEndpoints {
  static const String _base = '${ApiConstants.baseUrl}/epg';

  final String schedule = '$_base/schedule';
  final String createReminder = '$_base/reminder';
  final String reminders = '$_base/reminders';
  String deleteReminder(String id) => '$_base/reminder/$id';
}
