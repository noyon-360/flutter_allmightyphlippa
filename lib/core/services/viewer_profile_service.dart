import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutx_core/flutx_core.dart';
import 'package:get/get.dart';

import '../../features/bottom_nav/screens/bottom_nav_screen.dart';
import '../../features/viewer_profiles/models/viewer_profile.dart';
import '../../features/viewer_profiles/repositories/viewer_profile_repo.dart';
import '../../features/viewer_profiles/screens/who_is_watching_screen.dart';
import '../../features/viewer_profiles/utils/profile_start.dart';
import '../constants/key_constants.dart';
import 'watch_history_service.dart';

/// The viewer profile ("Who's Watching") this device is using.
///
/// Every API request carries its id as `X-Profile-ID` (see ApiClient), so
/// history, favourites, My List and reminders are per profile. The choice is
/// remembered on the device and cleared on sign-out.
class ViewerProfileService extends GetxService {
  static ViewerProfileService get to => Get.find<ViewerProfileService>();

  final FlutterSecureStorage _storage;
  ViewerProfileService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  ViewerProfileRepo get _repo => Get.find<ViewerProfileRepo>();

  final current = Rxn<ViewerProfile>();
  final profiles = <ViewerProfile>[].obs;
  final maxProfiles = 5.obs;
  final isLoading = false.obs;

  /// Read once at start-up, so requests made before the list loads still go
  /// to the profile this device used last.
  String? _storedId;
  bool _handlingGone = false;

  /// Sent as `X-Profile-ID`; null = the account's default profile.
  String? get headerProfileId => current.value?.id ?? _storedId;

  bool get canAddProfile => profiles.length < maxProfiles.value;

  Future<ViewerProfileService> init() async {
    try {
      _storedId = await _storage.read(key: KeyConstants.activeViewerProfileId);
    } catch (e) {
      DPrint.error('ViewerProfile: could not read saved profile: $e');
    }
    return this;
  }

  Future<bool> load() async {
    isLoading.value = true;
    final result = await _repo.list();
    isLoading.value = false;
    return result.fold(
      (failure) {
        DPrint.error('ViewerProfile: load failed: ${failure.message}');
        return false;
      },
      (success) {
        profiles.assignAll(success.data.profiles);
        maxProfiles.value = success.data.maxProfiles;
        final id = current.value?.id;
        if (id != null) {
          current.value = profiles.firstWhereOrNull((p) => p.id == id);
        }
        return true;
      },
    );
  }

  /// Opens the main app, asking "Who's Watching" first when needed.
  /// [askWhenSeveral]: app start (always ask when there are several). From
  /// playlist screens it only asks if no profile is chosen on this device.
  Future<void> openMainApp({bool askWhenSeveral = false}) async {
    if (!askWhenSeveral && current.value != null) {
      Get.offAll(() => const BottomNavScreen());
      return;
    }
    final loaded = await load();
    if (!loaded) {
      // Offline or server error: carry on with the profile used last time.
      Get.offAll(() => const BottomNavScreen());
      return;
    }
    final start = decideProfileStart(
      profiles,
      current.value?.id ?? _storedId,
      askWhenSeveral: askWhenSeveral,
    );
    if (start.showPicker) {
      Get.offAll(() => const WhoIsWatchingScreen());
    } else {
      await select(start.profile, openApp: true);
    }
  }

  /// Make [profile] the active one and (optionally) open the main app.
  Future<void> select(ViewerProfile? profile, {bool openApp = true}) async {
    current.value = profile;
    _storedId = profile?.id;
    try {
      if (profile == null) {
        await _storage.delete(key: KeyConstants.activeViewerProfileId);
      } else {
        await _storage.write(
          key: KeyConstants.activeViewerProfileId,
          value: profile.id,
        );
      }
    } catch (e) {
      DPrint.error('ViewerProfile: could not save choice: $e');
    }
    // History, Continue Watching and Home rows belong to the profile.
    if (Get.isRegistered<WatchHistoryService>()) {
      Get.find<WatchHistoryService>().getWatchHistory();
    }
    if (openApp) Get.offAll(() => const BottomNavScreen());
  }

  Future<String?> create(String name, String avatar) async {
    final result = await _repo.create(name: name.trim(), avatar: avatar);
    return result.fold((f) => f.message, (s) {
      profiles.add(s.data);
      return null;
    });
  }

  Future<String?> update(ViewerProfile profile, {String? name, String? avatar}) async {
    final result = await _repo.update(profile.id, name: name?.trim(), avatar: avatar);
    return result.fold((f) => f.message, (s) {
      final i = profiles.indexWhere((p) => p.id == profile.id);
      if (i >= 0) profiles[i] = s.data;
      if (current.value?.id == profile.id) current.value = s.data;
      return null;
    });
  }

  Future<String?> delete(ViewerProfile profile) async {
    final result = await _repo.delete(profile.id);
    return result.fold((f) => f.message, (_) {
      profiles.removeWhere((p) => p.id == profile.id);
      if (current.value?.id == profile.id) {
        current.value = null;
        _storedId = null;
        _storage.delete(key: KeyConstants.activeViewerProfileId);
      }
      return null;
    });
  }

  /// The backend says the profile in use no longer exists (deleted on
  /// another device): forget it and ask again.
  Future<void> handleProfileGone() async {
    if (_handlingGone) return;
    _handlingGone = true;
    try {
      current.value = null;
      _storedId = null;
      await _storage.delete(key: KeyConstants.activeViewerProfileId);
      await load();
      Get.offAll(() => const WhoIsWatchingScreen());
    } finally {
      _handlingGone = false;
    }
  }

  /// Sign-out: the next account starts fresh.
  void clear() {
    current.value = null;
    _storedId = null;
    profiles.clear();
  }
}
