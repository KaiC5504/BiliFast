import 'package:flutter/rendering.dart' show BoxHitTestResult, RenderProxyBox;
import 'package:flutter/widgets.dart';

/// Hit, it lets the touch go on to what lies under it too, so the player's gesture layer under the chrome joins the
/// arena: a still tap stays the control's, the first in it, while a drag or a hold is the layer's.
class SharedTouch extends SingleChildRenderObjectWidget {
  const SharedTouch({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSharedTouch();
}

class _RenderSharedTouch extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    super.hitTest(result, position: position);
    return false;
  }
}
