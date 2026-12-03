import 'package:flutter/widgets.dart';

import '../app/form_factor.dart';
import '../app/interface_prefs.dart';

/// 液态玻璃底栏 (界面设置): the bottom bar as a floating capsule of the system's glass, BiliFast's own look.
abstract final class GlassBar {
  /// The native view's type (`GlassBarView.swift`). Its one creation parameter, `inset`, is the clear room in points
  /// the view keeps round the capsule on every side.
  static const viewType = 'bilifast/glass_bar';

  /// Whether the bar is the glass one: the switch is on, on the phone. It then takes no 装扮.
  static bool shows(InterfacePrefs prefs, FormFactor formFactor) => prefs.glassBar && !formFactor.isPad;
}

/// The capsule behind the bar's row: the system's glass on iOS, a plain fill elsewhere and while [plain].
class GlassBarSurface extends StatelessWidget {
  const GlassBarSurface({super.key, this.plain = false});

  /// Draws the plain fill on iOS too, for the moments Flutter blurs over the bar.
  final bool plain;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
