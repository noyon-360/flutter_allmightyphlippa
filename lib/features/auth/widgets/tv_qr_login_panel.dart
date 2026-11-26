import 'package:flutter/material.dart';
import 'package:flutx_core/flutx_core.dart';
import 'package:get/get.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '/core/common/widgets/app_logo.dart';
import '/core/common/widgets/button_widgets.dart';
import '/core/config/app_palette.dart';
import '/core/constants/app_colors.dart';
import '/core/constants/assest_const.dart' hide Icons;
import '/features/auth/controller/tv_qr_login_controller.dart';
import '/features/auth/models/tv_login_models.dart';

/// The whole TV sign-in screen: steps + short code on the left, QR code on
/// the right (like YouTube's TV sign-in). A signed-in phone approves the
/// code, so there is no email / password form on TV: typing with a remote
/// is painful and new accounts are made in the phone app anyway.
class TvQrLoginPanel extends StatefulWidget {
  const TvQrLoginPanel({super.key});

  @override
  State<TvQrLoginPanel> createState() => _TvQrLoginPanelState();
}

class _TvQrLoginPanelState extends State<TvQrLoginPanel> {
  late final TvQrLoginController _ctrl;
  final _newCodeFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _ctrl = Get.put(TvQrLoginController());
    // The button is the only focusable thing on screen; without focus the
    // remote's OK does nothing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _newCodeFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _newCodeFocus.dispose();
    Get.delete<TvQrLoginController>();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Row(
          children: [
            Expanded(flex: 6, child: _buildSteps()),
            const SizedBox(width: 40),
            Obx(_buildQrCard),
          ],
        ),
      ),
    );
  }

  Widget _buildSteps() {
    final palette = context.palette;
    final stepStyle = TextStyle(
      color: palette.textSecondary,
      fontSize: 15,
      height: 1.4,
    );

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppLogo(
                height: 40,
                width: 40,
                borderRadius: 8,
                images: AssetsConstants.images.logo,
                fit: BoxFit.contain,
              ),
              Gap.w12,
              Text(
                'LABBY TV',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Gap.h24,
          Text(
            'Sign in with your phone',
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 30,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
          Gap.h16,
          Text(
            '1. Open the LABBY app on your phone and sign in '
            '(new here? Create a free account in the app).',
            style: stepStyle,
          ),
          Gap.h4,
          Text('2. Go to Profile → Sign in on a TV.', style: stepStyle),
          Gap.h4,
          Text('3. Scan the QR code or enter this code:', style: stepStyle),
          Gap.h12,
          Obx(_buildCodeArea),
          Gap.h20,
          Obx(
            () => SecondaryButton(
              text: _ctrl.state.value == TvQrLoginState.error
                  ? 'Try again'
                  : 'Get a new code',
              width: 220,
              height: 44,
              focusNode: _newCodeFocus,
              onSimplePressed: () {
                _ctrl.deniedNotice.value = false;
                _ctrl.requestCode();
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Code + status under the steps. A fixed height keeps the button from
  /// jumping while the state changes.
  Widget _buildCodeArea() {
    final palette = context.palette;
    final Widget child;
    switch (_ctrl.state.value) {
      case TvQrLoginState.loading:
        child = Text(
          'Getting a code…',
          style: TextStyle(color: palette.textSecondary, fontSize: 15),
        );
      case TvQrLoginState.signingIn:
        child = Text(
          'Signing you in…',
          style: TextStyle(color: palette.textPrimary, fontSize: 18),
        );
      case TvQrLoginState.error:
        child = Text(
          _ctrl.errorMessage.value,
          style: TextStyle(color: AppColors.red, fontSize: 15),
        );
      case TvQrLoginState.showingCode:
        child = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              TvLoginCodeFormat.display(_ctrl.code.value!.userCode),
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 36,
                fontWeight: FontWeight.w700,
                letterSpacing: 4,
              ),
            ),
            Gap.h4,
            Text(
              _ctrl.deniedNotice.value
                  ? 'The request was declined on the phone. Here is a new code.'
                  : 'Waiting for your phone…',
              style: TextStyle(
                color: _ctrl.deniedNotice.value
                    ? AppColors.red
                    : palette.textSecondary,
                fontSize: 14,
              ),
            ),
          ],
        );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: Align(alignment: Alignment.centerLeft, child: child),
    );
  }

  Widget _buildQrCard() {
    final state = _ctrl.state.value;
    final code = _ctrl.code.value;
    const size = 240.0;

    // Always black on white, whatever the theme: scanners need the contrast
    // and a quiet zone around the code.
    return Container(
      width: size + 32,
      height: size + 32,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primaryWhite,
        borderRadius: BorderRadius.circular(20),
      ),
      child: state == TvQrLoginState.showingCode && code != null
          ? QrImageView(
              data: TvLoginCodeFormat.qrPayload(code.userCode),
              size: size,
              padding: EdgeInsets.zero,
              backgroundColor: AppColors.primaryWhite,
            )
          : Center(
              child: state == TvQrLoginState.error
                  ? const Icon(Icons.qr_code_2, size: 96, color: Colors.black26)
                  : const CircularProgressIndicator(color: Colors.black54),
            ),
    );
  }
}
