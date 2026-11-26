import 'package:flutter/material.dart';
import '../../../core/extensions/input_decoration_extensions.dart';
import 'package:get/get.dart';

import '../../../core/common/widgets/button_widgets.dart';
import '../../../core/common/widgets/tv_focus_wrapper.dart';
import '../../../core/config/app_palette.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/viewer_profile_service.dart';
import '../../../core/utils/tv_device.dart';
import '../models/viewer_profile.dart';
import '../widgets/profile_avatar.dart';

/// Add a profile ([profile] null) or edit one: name, avatar, delete.
class EditViewerProfileScreen extends StatefulWidget {
  final ViewerProfile? profile;
  const EditViewerProfileScreen({super.key, this.profile});

  @override
  State<EditViewerProfileScreen> createState() =>
      _EditViewerProfileScreenState();
}

class _EditViewerProfileScreenState extends State<EditViewerProfileScreen> {
  final service = ViewerProfileService.to;
  late final TextEditingController _name = TextEditingController(
    text: widget.profile?.name ?? '',
  );
  late String _avatar = widget.profile?.avatar ?? _firstFreeAvatar();
  String? _error;
  bool _saving = false;

  bool get _isNew => widget.profile == null;

  /// New profiles start on an avatar nobody in the account uses yet.
  String _firstFreeAvatar() {
    final used = service.profiles.map((p) => p.avatar).toSet();
    return avatarKeys.firstWhere((k) => !used.contains(k), orElse: () => avatarKeys.first);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 20) {
      setState(() => _error = 'Name must be 1–20 characters.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = _isNew
        ? await service.create(name, _avatar)
        : await service.update(widget.profile!, name: name, avatar: _avatar);
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      setState(() => _error = error);
    } else {
      Get.back();
    }
  }

  Future<void> _delete() async {
    final profile = widget.profile!;
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        title: Text('Delete ${profile.name}?'),
        content: const Text(
          "This profile's history, favourites and My List will be deleted. "
          "This can't be undone.",
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Get.back(result: false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            child: const Text('Delete', style: TextStyle(color: AppColors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final error = await service.delete(profile);
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
    } else {
      Get.back();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: !TvDevice.isTv,
        title: Text(
          _isNew ? 'Add Profile' : 'Edit Profile',
          style: TextStyle(color: palette.textPrimary),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Center(child: ProfileAvatar(avatar: _avatar, size: 100)),
                const SizedBox(height: 20),
                TextField(
                  controller: _name,
                  autofocus: !TvDevice.isTv && _isNew,
                  maxLength: 20,
                  textInputAction: TextInputAction.done,
                  style: TextStyle(color: palette.textPrimary),
                  decoration: context.primaryInputDecoration.copyWith(
                    hintText: 'Profile name',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Choose an avatar',
                  style: TextStyle(color: palette.textSecondary, fontSize: 14),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final key in avatarKeys)
                      TvFocusWrapper(
                        // TV: start on the current avatar, not the name
                        // field (focusing a field opens the keyboard).
                        autofocus: TvDevice.isTv && key == _avatar,
                        onTap: () => setState(() => _avatar = key),
                        borderRadius: 14,
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: key == _avatar
                                  ? AppColors.red
                                  : Colors.transparent,
                              width: 3,
                            ),
                          ),
                          child: ProfileAvatar(avatar: key, size: 56),
                        ),
                      ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(_error!, style: const TextStyle(color: AppColors.red)),
                ],
                const SizedBox(height: 24),
                PrimaryButton(
                  text: _saving ? 'Saving…' : 'Save',
                  tag: 'saveViewerProfile',
                  onSimplePressed: _saving ? null : _save,
                ),
                if (!_isNew && !widget.profile!.isDefault) ...[
                  const SizedBox(height: 12),
                  Center(
                    child: TvFocusWrapper(
                      onTap: _delete,
                      borderRadius: 20,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Text(
                          'Delete Profile',
                          style: TextStyle(color: AppColors.red, fontSize: 15),
                        ),
                      ),
                    ),
                  ),
                ],
                if (!_isNew && widget.profile!.isDefault)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      "This is the account's main profile, so it can't be deleted.",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
