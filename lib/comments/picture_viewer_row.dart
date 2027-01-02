import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../shared/original_picture.dart';
import '../shared/theme.dart';

/// The picture viewer's top row over its pictures (103, 287, 288), its top on the safe area's: ×, 查看原图, which picture
/// of how many, and ⋮. Lets touches between them through.
class PictureViewerRow extends StatelessWidget {
  const PictureViewerRow({
    super.key,
    required this.index,
    required this.count,
    required this.original,
    required this.onClose,
    required this.onOriginal,
    required this.onMore,
  });

  final int index;
  final int count;

  /// The picture on screen's original; null when it has none to offer.
  final OriginalPicture? original;
  final VoidCallback onClose;
  final VoidCallback onOriginal;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context);
    const target = CommentTextTheme.viewerRowTarget;
    const targetTop = CommentTextTheme.viewerRowCentre - target / 2;
    return SizedBox(
      height: CommentTextTheme.viewerRowCentre * 2,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: inset.left + CommentTextTheme.viewerCloseCentreLeft - target / 2,
            top: targetTop,
            child: _Icon(label: '关闭', art: 'assets/images/comments/viewer_close.png', onTap: onClose),
          ),
          if (original case final original?)
            Center(
              child: _OriginalPill(original: original, onTap: onOriginal),
            ),
          if (count > 1)
            Positioned(
              right: inset.right + CommentTextTheme.viewerCountRight,
              top: 0,
              bottom: CommentTextTheme.viewerRightLift * 2,
              // Read with each picture, as 图片 1/2.
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Center(child: Text('${index + 1} / $count', style: _style(CommentTextTheme.viewerCountText))),
                ),
              ),
            ),
          if (count > 0)
            Positioned(
              right: inset.right + CommentTextTheme.viewerMoreCentreRight - target / 2,
              top: targetTop - CommentTextTheme.viewerRightLift,
              child: _Icon(label: '更多', art: 'assets/images/comments/viewer_more.png', onTap: onMore),
            ),
        ],
      ),
    );
  }
}

TextStyle _style(double size) => TextStyle(
  fontFamily: BiliFonts.family,
  fontFamilyFallback: BiliFonts.fallback,
  fontSize: size,
  color: CommentTextTheme.viewerText,
);

class _Icon extends StatelessWidget {
  const _Icon({required this.label, required this.art, required this.onTap});

  final String label;
  final String art;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox.square(
        dimension: CommentTextTheme.viewerRowTarget,
        child: Center(
          child: Image.asset(
            art,
            width: CommentTextTheme.viewerRowIcon,
            height: CommentTextTheme.viewerRowIcon,
            filterQuality: FilterQuality.medium,
          ),
        ),
      ),
    ),
  );
}

/// 查看原图 with the original's size, its progress while it loads, and nothing once it is drawn. A tap on the progress
/// goes no further: it would close the viewer.
class _OriginalPill extends StatelessWidget {
  const _OriginalPill({required this.original, required this.onTap});

  final OriginalPicture original;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: original,
    builder: (context, _) {
      if (original.stage == OriginalStage.ready) return const SizedBox.shrink();
      final loading = original.stage == OriginalStage.loading;
      final progress = '${(original.progress * 100).clamp(0, 100).floor()}%';
      final tap = loading ? null : onTap;
      return Semantics(
        button: !loading,
        label: loading ? '原图加载中' : '查看原图',
        value: loading ? progress : null,
        onTap: tap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: tap,
          child: SizedBox(
            height: CommentTextTheme.viewerRowTarget,
            child: Center(
              widthFactor: 1,
              child: Container(
                key: const ValueKey('picture-original'),
                height: CommentTextTheme.viewerPillHeight,
                padding: const EdgeInsets.symmetric(horizontal: CommentTextTheme.viewerPillPad),
                decoration: const ShapeDecoration(color: CommentTextTheme.viewerPillFill, shape: StadiumBorder()),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    loading ? progress : '查看原图${originalSizeLabel(original.picture.sizeKb)}',
                    maxLines: 1,
                    softWrap: false,
                    style: _style(CommentTextTheme.viewerPillText),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// `（394K）` or `（1.3M）`; empty when Bilibili doesn't say.
@visibleForTesting
String originalSizeLabel(double kb) {
  if (kb <= 0) return '';
  final whole = math.max(1, kb.round());
  return whole < 1024 ? '（${whole}K）' : '（${(kb / 1024).toStringAsFixed(1)}M）';
}
