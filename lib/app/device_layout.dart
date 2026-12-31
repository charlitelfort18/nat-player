import 'dart:io';

import 'package:material_ui/material_ui.dart';

enum DeviceFormFactor {
  phone,
  tabletPortrait,
  tabletLandscape,
  tv,
}

/// Properly distinguishes iPhone, iPad (Portrait & Landscape, live on rotation),
/// and Fire TV (Fire OS / Android TV). Never misclassifies landscape iPads as Fire TV.
class DeviceLayout {
  static DeviceFormFactor formFactor(
    BuildContext context, {
    bool? forceTvMode,
  }) {
    if (forceTvMode == true) return DeviceFormFactor.tv;
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;

    if (forceTvMode == null &&
        Platform.isAndroid &&
        isLandscape &&
        size.width >= 900) {
      return DeviceFormFactor.tv;
    }

    if (size.shortestSide >= 600) {
      return isLandscape
          ? DeviceFormFactor.tabletLandscape
          : DeviceFormFactor.tabletPortrait;
    }
    return DeviceFormFactor.phone;
  }

  static bool isTv(BuildContext context, {bool? forceTvMode}) =>
      formFactor(context, forceTvMode: forceTvMode) == DeviceFormFactor.tv;

  static bool isTablet(BuildContext context, {bool? forceTvMode}) {
    final ff = formFactor(context, forceTvMode: forceTvMode);
    return ff == DeviceFormFactor.tabletPortrait ||
        ff == DeviceFormFactor.tabletLandscape;
  }

  static bool isTabletLandscape(BuildContext context, {bool? forceTvMode}) =>
      formFactor(context, forceTvMode: forceTvMode) ==
      DeviceFormFactor.tabletLandscape;

  static double horizontalPadding(BuildContext context, {bool? forceTvMode}) {
    switch (formFactor(context, forceTvMode: forceTvMode)) {
      case DeviceFormFactor.tv:
        return 36.0;
      case DeviceFormFactor.tabletLandscape:
        return 28.0;
      case DeviceFormFactor.tabletPortrait:
        return 22.0;
      case DeviceFormFactor.phone:
        return 16.0;
    }
  }

  static double posterWidth(BuildContext context, {bool? forceTvMode}) {
    switch (formFactor(context, forceTvMode: forceTvMode)) {
      case DeviceFormFactor.tv:
        return 158.0;
      case DeviceFormFactor.tabletLandscape:
        return 154.0;
      case DeviceFormFactor.tabletPortrait:
        return 148.0;
      case DeviceFormFactor.phone:
        return 124.0;
    }
  }

  static double continueWatchingWidth(
    BuildContext context, {
    bool? forceTvMode,
  }) {
    switch (formFactor(context, forceTvMode: forceTvMode)) {
      case DeviceFormFactor.tv:
        return 268.0;
      case DeviceFormFactor.tabletLandscape:
        return 260.0;
      case DeviceFormFactor.tabletPortrait:
        return 236.0;
      case DeviceFormFactor.phone:
        return 205.0;
    }
  }

  static double heroHeight(BuildContext context, {bool? forceTvMode}) {
    final size = MediaQuery.sizeOf(context);
    switch (formFactor(context, forceTvMode: forceTvMode)) {
      case DeviceFormFactor.tv:
        return 420.0;
      case DeviceFormFactor.tabletLandscape:
        return (size.height * 0.56).clamp(360.0, 480.0);
      case DeviceFormFactor.tabletPortrait:
        return (size.height * 0.44).clamp(380.0, 500.0);
      case DeviceFormFactor.phone:
        return (size.height * 0.50).clamp(340.0, 440.0);
    }
  }

  static int gridColumns(BuildContext context, {bool? forceTvMode}) {
    final width = MediaQuery.sizeOf(context).width;
    switch (formFactor(context, forceTvMode: forceTvMode)) {
      case DeviceFormFactor.tv:
        return 6;
      case DeviceFormFactor.tabletLandscape:
        return (width / 175).floor().clamp(5, 7);
      case DeviceFormFactor.tabletPortrait:
        return (width / 175).floor().clamp(4, 5);
      case DeviceFormFactor.phone:
        return width > 500 ? 4 : 3;
    }
  }
}
