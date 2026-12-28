import 'package:flutter/widgets.dart';

import '../danmaku/danmaku_layer.dart';
import '../player/bili_player.dart' show FitMode;

/// The iPad's video, laid out once at the size its picture has on the whole [screen] and scaled from there to wherever
/// the picture is in its box. iOS lays a playing video out anew for every size its view gets and falls behind when
/// that is every frame; a transform costs it nothing, so the grow into full screen, the shrink and the grip stay smooth.
///
/// Until the [video]'s shape is known it is laid out as its box. Always the same widgets, so the native view is never
/// made again.
class SteadyPicture extends StatelessWidget {
  const SteadyPicture({super.key, required this.screen, required this.fit, required this.video, required this.child});

  final Size screen;
  final FitMode fit;
  final Size? video;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final box = constraints.biggest;
      final here = videoPicture(box, fit: fit, video: video);
      final full = videoPicture(screen, fit: fit, video: video);
      final known = here != null && full != null && !here.isEmpty && !full.isEmpty;
      final laidOut = known ? full.size : box;
      return ClipRect(
        // Only 填充's picture reaches past the box. A clip that cuts nothing would still cost iOS a mask.
        clipBehavior: known && fit == FitMode.fill ? Clip.hardEdge : Clip.none,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: laidOut.width,
          maxWidth: laidOut.width,
          minHeight: laidOut.height,
          maxHeight: laidOut.height,
          child: Transform(
            transform: known
                ? (Matrix4.translationValues(here.left, here.top, 0)
                    ..scaleByDouble(here.width / full.width, here.height / full.height, 1, 1))
                : Matrix4.identity(),
            child: child,
          ),
        ),
      );
    },
  );
}
