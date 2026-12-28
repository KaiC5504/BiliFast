import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../shared/theme.dart';

/// [child] with the safe area's top held at the largest seen, [PadFullScreenTheme.statusBar] at least. iOS reports none
/// while the status bar is hidden with the controls, and whatever hangs from it would jump as they come and go.
class HeldTopInset extends StatefulWidget {
  const HeldTopInset({super.key, required this.child});

  final Widget child;

  @override
  State<HeldTopInset> createState() => _HeldTopInsetState();
}

class _HeldTopInsetState extends State<HeldTopInset> {
  double _top = PadFullScreenTheme.statusBar;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _top = math.max(_top, MediaQuery.paddingOf(context).top);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(padding: media.padding.copyWith(top: _top)),
      child: widget.child,
    );
  }
}
