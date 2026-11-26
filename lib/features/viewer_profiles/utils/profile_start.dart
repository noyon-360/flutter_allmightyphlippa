import '../models/viewer_profile.dart';

/// What happens when the app opens (or after sign-in / choosing a playlist).
class ProfileStart {
  /// Show "Who's Watching".
  final bool showPicker;

  /// Otherwise, go straight in with this profile (null: the backend's default
  /// is used, e.g. when the list couldn't be loaded).
  final ViewerProfile? profile;

  const ProfileStart.picker() : showPicker = true, profile = null;
  const ProfileStart.use(this.profile) : showPicker = false;
}

/// One profile: never ask. Several: ask when the app opens ([askWhenSeveral],
/// with the last one highlighted), or when this device hasn't chosen one yet
/// or the chosen one was deleted elsewhere.
ProfileStart decideProfileStart(
  List<ViewerProfile> profiles,
  String? lastProfileId, {
  required bool askWhenSeveral,
}) {
  if (profiles.isEmpty) return const ProfileStart.use(null);
  ViewerProfile? last;
  for (final p in profiles) {
    if (p.id == lastProfileId) last = p;
  }
  if (profiles.length > 1 && (askWhenSeveral || last == null)) {
    return const ProfileStart.picker();
  }
  final fallback = profiles.firstWhere(
    (p) => p.isDefault,
    orElse: () => profiles.first,
  );
  return ProfileStart.use(last ?? fallback);
}
