import 'package:flutter_almightyflippa/core/utils/tv_device.dart';
import 'package:flutter/material.dart';
import '../../../core/common/widgets/tv_key_scroll.dart';
import 'package:flutx_core/flutx_core.dart';
import '../../../core/constants/assest_const.dart';
import 'package:flutter_almightyflippa/core/config/app_palette.dart';

class AboutAppScreen extends StatelessWidget {
  const AboutAppScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        backgroundColor: context.palette.background,
        elevation: 0,
        // TV: the remote's Back does this (client: no on-screen back).
        automaticallyImplyLeading: !TvDevice.isTv,
        leading: TvDevice.isTv ? null : BackButton(color: context.palette.textPrimary),
        title: Text(
          'About App',
          style: TextStyle(
            color: context.palette.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: TvKeyScroll(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Gap.h48,
              Center(
                child: Image.asset(
                  AssetsConstants.images.logo,
                  width: 150,
                  height: 150,
                  fit: BoxFit.contain,
                ),
              ),
              Gap.h24,
              Text(
                'LABBY TV',
                style: TextStyle(
                  color: context.palette.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                'Version 1.0.0',
                style: TextStyle(color: context.palette.textSecondary, fontSize: 14),
              ),
              Gap.h48,
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'About Us',
                  style: TextStyle(
                    color: context.palette.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Gap.h16,
              Text(
                'Welcome to LABBY TV, your ultimate destination for high-quality video streaming. We provide a vast collection of movies and series for your entertainment.',
                style: TextStyle(
                  color: context.palette.textSecondary,
                  fontSize: 14,
                  height: 1.6,
                ),
              ),
              Gap.h24,
              Text(
                'Our mission is to deliver a seamless and enjoyable viewing experience to our users worldwide. Thank you for choosing LABBY TV.',
                style: TextStyle(
                  color: context.palette.textSecondary,
                  fontSize: 14,
                  height: 1.6,
                ),
              ),
              Gap.h48,
              Text(
                '© 2026 LABBY TV. All rights reserved.',
                style: TextStyle(color: context.palette.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
