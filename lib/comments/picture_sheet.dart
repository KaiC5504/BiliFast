import 'package:bili_core/api.dart' show CommentPicture;
import 'package:flutter/widgets.dart';

/// The picture viewer's ⋮ sheet (104) over the whole box it is given, up while [open] is true: 分享's targets and
/// 保存图片 for [picture]. ×, the dim and a choice set [open] false; lets touches through when it is down.
class PictureSheet extends StatefulWidget {
  const PictureSheet({super.key, required this.open, required this.picture});

  final ValueNotifier<bool> open;
  final CommentPicture picture;

  @override
  State<PictureSheet> createState() => _PictureSheetState();
}

class _PictureSheetState extends State<PictureSheet> {
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
