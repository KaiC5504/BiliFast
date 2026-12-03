import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../app/form_factor.dart';
import '../app/interface_prefs.dart';
import '../shared/theme.dart';

/// 液态玻璃底栏 (界面设置): the bottom bar as a floating capsule of the system's glass, BiliFast's own look.
abstract final class GlassBar {
  /// The native view's type (`GlassBarView.swift`). Its one creation parameter, `inset`, is the clear room in points
  /// the view keeps round the capsule on every side.
  static const viewType = 'bilifast/glass_bar';

  /// Whether the bar is the glass one: the switch is on, on the phone. It then takes no 装扮.
  static bool shows(InterfacePrefs prefs, FormFactor formFactor) => prefs.glassBar && !formFactor.isPad;
}

/// The capsule behind the bar's row: the system's glass on iOS, a plain fill elsewhere and while [plain]. Laid out
/// at the capsule grown by [GlassBarTheme.room] on every side; it takes no touches.
class GlassBarSurface extends StatelessWidget {
  const GlassBarSurface({super.key, this.plain = false});

  /// Draws the plain fill on iOS too, for the moments Flutter blurs over the bar.
  final bool plain;

  static bool get _native => defaultTargetPlatform == TargetPlatform.iOS && !kIsWeb;

  @override
  Widget build(BuildContext context) {
    final capsule = IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.all(GlassBarTheme.room),
        child: DecoratedBox(
          key: const ValueKey('glass-bar-plain'),
          decoration: ShapeDecoration(
            color: GlassBarTheme.plainFill,
            shape: StadiumBorder(
              side: BorderSide(color: GlassBarTheme.plainRim, width: GlassBarTheme.plainRimWidth),
            ),
          ),
        ),
      ),
    );
    if (!_native) return capsule;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Kept while plain, only left out of the frame: a view made again would leave the row bare for the frames
        // it takes to come up.
        Offstage(
          offstage: plain,
          child: const IgnorePointer(
            child: UiKitView(
              key: ValueKey('glass-bar-native'),
              viewType: GlassBar.viewType,
              creationParams: <String, Object?>{'inset': GlassBarTheme.room},
              creationParamsCodec: StandardMessageCodec(),
              hitTestBehavior: PlatformViewHitTestBehavior.transparent,
            ),
          ),
        ),
        if (plain) capsule,
      ],
    );
  }
}
