import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/common/widgets/tv_focus_wrapper.dart';
import '../../../core/config/app_palette.dart';
import '../../../core/services/viewer_profile_service.dart';
import '../models/viewer_profile.dart';
import '../widgets/profile_avatar.dart';
import 'edit_viewer_profile_screen.dart';

/// "Who's Watching": pick a profile, add one, or manage them (Netflix-style).
/// Opened at start-up when the account has several profiles, and from
/// Profile → Switch profile.
class WhoIsWatchingScreen extends StatefulWidget {
  const WhoIsWatchingScreen({super.key});

  @override
  State<WhoIsWatchingScreen> createState() => _WhoIsWatchingScreenState();
}

class _WhoIsWatchingScreenState extends State<WhoIsWatchingScreen> {
  final service = ViewerProfileService.to;
  bool _managing = false;

  @override
  void initState() {
    super.initState();
    if (service.profiles.isEmpty) service.load();
  }

  Future<void> _openEditor([ViewerProfile? profile]) async {
    await Get.to(() => EditViewerProfileScreen(profile: profile));
    if (mounted) setState(() {});
  }

  void _onTap(ViewerProfile profile) {
    if (_managing) {
      _openEditor(profile);
    } else {
      service.select(profile);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Obx(() {
              final profiles = service.profiles;
              final lastId = service.headerProfileId;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _managing ? 'Manage Profiles' : "Who's watching?",
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 28),
                  if (service.isLoading.value && profiles.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    )
                  else
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 20,
                      runSpacing: 20,
                      children: [
                        for (final p in profiles)
                          _ProfileTile(
                            profile: p,
                            managing: _managing,
                            // The profile used last (or the main one) gets
                            // focus, so OK straight away continues as before.
                            autofocus: lastId == null
                                ? p.isDefault
                                : p.id == lastId,
                            onTap: () => _onTap(p),
                          ),
                        if (service.canAddProfile)
                          _AddTile(onTap: () => _openEditor()),
                      ],
                    ),
                  const SizedBox(height: 32),
                  TvFocusWrapper(
                    onTap: () => setState(() => _managing = !_managing),
                    borderRadius: 24,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: palette.textSecondary),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Text(
                        _managing ? 'Done' : 'Manage Profiles',
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _ProfileTile extends StatelessWidget {
  final ViewerProfile profile;
  final bool managing;
  final bool autofocus;
  final VoidCallback onTap;

  const _ProfileTile({
    required this.profile,
    required this.managing,
    required this.autofocus,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TvFocusWrapper(
      onTap: onTap,
      autofocus: autofocus,
      borderRadius: 18,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: SizedBox(
          width: 110,
          child: Column(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  ProfileAvatar(avatar: profile.avatar, size: 96),
                  if (managing)
                    Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(17),
                      ),
                      child: const Icon(
                        Icons.edit,
                        color: Colors.white,
                        size: 36,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                profile.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.textPrimary, fontSize: 15),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  final VoidCallback onTap;
  const _AddTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TvFocusWrapper(
      onTap: onTap,
      borderRadius: 18,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: SizedBox(
          width: 110,
          child: Column(
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  border: Border.all(color: palette.textSecondary, width: 2),
                  borderRadius: BorderRadius.circular(17),
                ),
                child: Icon(Icons.add, color: palette.textSecondary, size: 44),
              ),
              const SizedBox(height: 8),
              Text(
                'Add Profile',
                style: TextStyle(color: palette.textSecondary, fontSize: 15),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
