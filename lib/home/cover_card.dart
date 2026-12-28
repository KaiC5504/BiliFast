import 'package:flutter/widgets.dart';

import '../app/form_factor.dart';
import '../shared/theme.dart';

/// A cover with [below] under it: on the iPhone one card on [fill], cut to [corners]; on the iPad bare, the cover's own
/// corners round.
class CoverCard extends StatelessWidget {
  const CoverCard({
    super.key,
    required this.cover,
    required this.below,
    required this.corners,
    required this.fill,
    this.mainAxisSize = MainAxisSize.max,
  });

  final Widget cover;
  final List<Widget> below;
  final BorderRadius corners;
  final Color fill;
  final MainAxisSize mainAxisSize;

  @override
  Widget build(BuildContext context) {
    final pad = FormFactor.of(context).isPad;
    final column = Column(
      mainAxisSize: mainAxisSize,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pad) ClipRRect(borderRadius: BorderRadius.circular(PadIslandTheme.coverRadius), child: cover) else cover,
        ...below,
      ],
    );
    if (pad) return column;
    return ClipRRect(
      borderRadius: corners,
      child: ColoredBox(color: fill, child: column),
    );
  }
}
