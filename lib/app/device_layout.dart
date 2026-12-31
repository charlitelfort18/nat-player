import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Determines whether to render the 10-foot Fire TV (D-pad) layout or iOS touch layout.
class DeviceLayout {
  static bool isTv(BuildContext context, {bool? forceTvMode}) {
    if (forceTvMode != null) return forceTvMode;
    final size = MediaQuery.sizeOf(context);
    final isLandscapeWide = size.width >= 900 && size.width > size.height;
    // Fire OS runs on Android in landscape widescreen (>= 900dp)
    if (Platform.isAndroid && isLandscapeWide) return true;
    return size.width >= 1024 && size.width > size.height;
  }

  static double horizontalPadding(BuildContext context, {bool? forceTvMode}) {
    return isTv(context, forceTvMode: forceTvMode) ? 36.0 : 16.0;
  }
}
