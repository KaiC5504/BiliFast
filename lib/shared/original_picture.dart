import 'dart:io';

import 'package:bili_core/api.dart' show CommentPicture;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

enum OriginalStage { idle, loading, ready }

/// One picture's original, fetched when asked and drawn by [OriginalPictureView].
class OriginalPicture extends ChangeNotifier {
  OriginalPicture(this.picture);

  final CommentPicture picture;

  /// Whether Bilibili's CDN serves [picture] scaled, so that its original is a picture of its own.
  static bool offered(CommentPicture picture) => throw UnimplementedError();

  /// The original's file with the extension its bytes call for, downloaded unless it is stored already.
  static Future<File> file(CommentPicture picture) => throw UnimplementedError();

  OriginalStage get stage => OriginalStage.idle;

  /// 0 to 1 while [OriginalStage.loading].
  double get progress => 0;

  /// Downloads and decodes it for a viewer of [box]; true once it can be drawn. On a failure it is
  /// [OriginalStage.idle] again. Never throws.
  Future<bool> load({required Size box, required double devicePixelRatio, required bool long}) =>
      throw UnimplementedError();
}

/// [original] over the whole of its picture's room (fitted inside the viewer, or a [long] one's full width and height),
/// with [under] until it is drawn there and wherever it is not.
class OriginalPictureView extends StatelessWidget {
  const OriginalPictureView({
    super.key,
    required this.original,
    required this.box,
    required this.long,
    required this.transform,
    required this.under,
  });

  final OriginalPicture original;

  /// The viewer's size.
  final Size box;
  final bool long;

  /// The viewer's zoom and scroll, which say what part of a long picture is on screen.
  final ValueListenable<Matrix4> transform;
  final Widget under;

  @override
  Widget build(BuildContext context) => under;
}
