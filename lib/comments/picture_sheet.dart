import 'dart:async';

import 'package:bili_core/api.dart' show CommentPicture;
import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/widgets.dart';

import '../search/results/video_row.dart' show searchStyle;
import '../shared/share_sheet_parts.dart';
import '../shared/sheet_pull.dart';
import '../shared/theme.dart';
import 'picture_actions.dart';

/// 104's share targets, in its order.
enum PictureShareTarget {
  qq('QQ', 'assets/images/home/hot_share_qq.png'),
  qzone('QQ空间', 'assets/images/comments/share_qzone.png'),
  weChat('微信', 'assets/images/home/hot_share_wechat.png'),
  moments('朋友圈', 'assets/images/home/hot_share_moments.png');

  const PictureShareTarget(this.label, this.asset);

  final String label;
  final String asset;
}

/// The picture viewer's ⋮ sheet (104) over the whole box it is given, up while [open] is true: 分享's targets, each
/// handing [picture] to iOS's share sheet, and 保存图片. ×, the dim, a pull down and a choice set [open] false; lets
/// touches through when it is down.
class PictureSheet extends StatefulWidget {
  const PictureSheet({super.key, required this.open, required this.picture, this.actions});

  final ValueNotifier<bool> open;
  final CommentPicture picture;

  /// [PictureActions.shared] unless given.
  final PictureActions? actions;

  @override
  State<PictureSheet> createState() => _PictureSheetState();
}

class _PictureSheetState extends State<PictureSheet> with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(vsync: this);
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _motion,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  /// Up, or still going away after a close.
  bool _shown = false;

  PictureActions get _actions => widget.actions ?? PictureActions.shared;

  @override
  void initState() {
    super.initState();
    widget.open.addListener(_changed);
    _motion.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && !widget.open.value && mounted) setState(() => _shown = false);
    });
    if (widget.open.value) {
      _shown = true;
      _motion.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    _motion
      ..duration = still ? Duration.zero : PictureSheetTheme.rise
      ..reverseDuration = still ? Duration.zero : PictureSheetTheme.fall;
  }

  @override
  void didUpdateWidget(PictureSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.open, widget.open)) return;
    oldWidget.open.removeListener(_changed);
    widget.open.addListener(_changed);
    _follow();
  }

  @override
  void dispose() {
    widget.open.removeListener(_changed);
    _curve.dispose();
    _motion.dispose();
    super.dispose();
  }

  void _changed() => setState(_follow);

  void _follow() {
    if (widget.open.value) {
      _shown = true;
      unawaited(_motion.forward());
    } else if (_shown) {
      unawaited(_motion.reverse());
    }
  }

  void _close() => widget.open.value = false;

  void _share(BuildContext target) {
    final box = target.findRenderObject()! as RenderBox;
    final from = box.localToGlobal(Offset.zero) & box.size;
    _close();
    unawaited(_actions.share(context, widget.picture, from: from));
  }

  void _save() {
    _close();
    unawaited(_actions.save(context, widget.picture));
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) return const SizedBox.shrink();
    final open = widget.open.value;
    return IgnorePointer(
      ignoring: !open,
      child: ExcludeSemantics(
        excluding: !open,
        child: BlockSemantics(
          blocking: open,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('picture-sheet-dim'),
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: _close,
                  // Taken here, or the viewer around the sheet would throw its picture away.
                  onVerticalDragUpdate: (_) {},
                  child: FadeTransition(
                    opacity: _curve,
                    child: const ColoredBox(color: PictureSheetTheme.dim),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(_curve),
                  child: SheetPullDown(open: open, onClose: _close, child: _sheet(context)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheet(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Container(
      key: const ValueKey('picture-sheet'),
      height: PictureSheetTheme.height + MediaQuery.paddingOf(context).bottom,
      decoration: BoxDecoration(
        color: PictureSheetTheme.fill,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(PictureSheetTheme.radius)),
      ),
      child: Stack(
        children: [
          Positioned(
            left: PictureSheetTheme.titleLeft,
            top: PictureSheetTheme.titleCentre - PictureSheetTheme.titleLine / 2,
            height: PictureSheetTheme.titleLine,
            child: Semantics(
              header: true,
              child: Text(
                '分享',
                maxLines: 1,
                style: searchStyle(
                  PictureSheetTheme.titleText,
                  PictureSheetTheme.ink,
                  line: PictureSheetTheme.titleLine,
                  weight: PictureSheetTheme.titleWeight,
                ),
              ),
            ),
          ),
          Positioned(
            right: PictureSheetTheme.closeCentreRight - HotListTheme.closeTarget / 2,
            top: PictureSheetTheme.titleCentre - HotListTheme.closeTarget / 2,
            width: HotListTheme.closeTarget,
            height: HotListTheme.closeTarget,
            child: ShareSheetClose(
              key: const ValueKey('picture-sheet-close'),
              ink: PictureSheetTheme.ink,
              onTap: _close,
            ),
          ),
          Positioned(
            left: PictureSheetTheme.targetsLeft,
            top: PictureSheetTheme.targetIconTop,
            child: Row(
              children: [
                for (final target in PictureShareTarget.values)
                  Builder(
                    builder: (context) => ShareSheetTarget(
                      key: ValueKey('picture-share-${target.name}'),
                      label: target.label,
                      ink: PictureSheetTheme.ink,
                      icon: Image.asset(
                        target.asset,
                        width: HotListTheme.targetIcon,
                        height: HotListTheme.targetIcon,
                        excludeFromSemantics: true,
                      ),
                      onTap: () => _share(context),
                    ),
                  ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: PictureSheetTheme.ruleTop,
            height: PictureSheetTheme.rule,
            child: ColoredBox(color: PictureSheetTheme.ruleInk),
          ),
          Positioned(
            left: PictureSheetTheme.targetsLeft,
            top: PictureSheetTheme.saveTop,
            child: ShareSheetTarget(
              key: const ValueKey('picture-save'),
              label: '保存图片',
              ink: PictureSheetTheme.ink,
              icon: SizedBox.square(
                dimension: HotListTheme.targetIcon,
                child: CustomPaint(
                  painter: _SavePainter(fill: PictureSheetTheme.saveFill, ink: PictureSheetTheme.saveInk),
                ),
              ),
              onTap: _save,
            ),
          ),
        ],
      ),
    ),
  );
}

/// 保存图片's circle and its framed landscape, measured off 104: the APK has neither.
class _SavePainter extends CustomPainter {
  const _SavePainter({required this.fill, required this.ink});

  final Color fill;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    const glyph = PictureSheetTheme.saveGlyph;
    const stroke = PictureSheetTheme.saveGlyphStroke;
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final frame = RRect.fromRectAndRadius((Offset.zero & glyph).deflate(stroke / 2), const Radius.circular(3.2));
    canvas
      ..drawCircle(size.center(Offset.zero), size.shortestSide / 2, Paint()..color = fill)
      ..save()
      ..translate((size.width - glyph.width) / 2, (size.height - glyph.height) / 2)
      ..drawRRect(frame, line)
      ..drawCircle(const Offset(13.35, 6.8), 2, line)
      ..drawPath(
        Path()
          ..moveTo(1.2, 15.3)
          ..lineTo(5.1, 11.85)
          ..quadraticBezierTo(6.3, 10.8, 7.5, 11.75)
          ..lineTo(9.1, 13.1)
          ..quadraticBezierTo(10.1, 14, 11.3, 13.3)
          ..lineTo(12.5, 12.5)
          ..quadraticBezierTo(13.75, 11.65, 15, 12.5)
          ..lineTo(18.8, 15.1),
        line,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_SavePainter oldDelegate) => oldDelegate.fill != fill || oldDelegate.ink != ink;
}
