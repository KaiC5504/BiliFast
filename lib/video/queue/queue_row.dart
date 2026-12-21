import 'dart:async';
import 'dart:ui' as ui;

import 'package:bili_core/logic.dart' show CountFormat, TimeFormat;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../player/bili_player.dart' show PlayerStatus;
import '../../player_ui/panels/panel_glyphs.dart';
import '../../shared/remote_image.dart';
import '../../shared/theme.dart';
import '../intro/collection_row.dart' show PlayingBars;
import 'play_queue.dart';

/// The inks a row draws in: the sheet's follow the app's palette (296), landscape's 选集 keeps the night one (298).
@immutable
final class QueueRowInks {
  const QueueRowInks({
    required this.text,
    required this.meta,
    required this.playing,
    required this.rule,
    required this.progress,
    required this.footer,
    required this.bars,
    required this.up,
    required this.link,
  });

  QueueRowInks.sheet()
    : text = BiliColors.text,
      meta = BiliColors.secondaryText,
      playing = QueueTheme.playing,
      rule = BiliColors.divider,
      progress = QueueTheme.progress,
      footer = QueueTheme.footerInk,
      bars = QueueTheme.barsInk,
      up = BiliColors.secondaryText,
      link = BiliColors.link;

  static const panel = QueueRowInks(
    text: QueueTheme.panelText,
    meta: QueueTheme.panelMeta,
    playing: QueueTheme.panelPlaying,
    rule: QueueTheme.panelRule,
    progress: QueueTheme.panelProgress,
    footer: QueueTheme.panelFooter,
    bars: QueueTheme.panelBars,
    up: QueueTheme.panelUp,
    link: QueueTheme.panelLink,
  );

  final Color text;
  final Color meta;
  final Color playing;
  final Color rule;
  final Color progress;
  final Color footer;
  final Color bars;

  /// The `UP` badge before the uploader's name.
  final Color up;

  /// 点击重试's.
  final Color link;
}

/// A video of the queue as 296 and 298 draw it, [QueueTheme.rowExtent] tall: the cover with its duration and watched
/// line, the title in two lines (pink after the moving bars while it plays), the uploader, the counts or a [note] in
/// their place and, in the sheet, ⋮. Every row but the first has the hairline over it.
class QueueRow extends StatelessWidget {
  const QueueRow({
    super.key,
    required this.item,
    required this.playing,
    required this.divider,
    required this.inks,
    required this.onTap,
    this.onMore,
    this.danmaku = true,
    this.textRight = BiliMetrics.gutter,
    this.cover,
    this.note,
    this.noteInk,
    this.status,
  });

  final QueueItem item;
  final bool playing;
  final bool divider;
  final QueueRowInks inks;
  final VoidCallback onTap;

  /// ⋮, drawn only with it.
  final VoidCallback? onMore;

  /// The danmaku count after the plays; landscape's 选集 has none.
  final bool danmaku;

  /// Where the text ends before the row's right edge.
  final double textRight;

  /// The cover's picture in place of [QueueItem.cover]'s download: an offline part's, from the phone.
  final Widget? cover;

  /// A line in place of the counts (an offline part's size), in [noteInk] or else the meta grey.
  final String? note;
  final Color? noteInk;

  /// The player's: the bars move only while it plays. Without it they always move.
  final ValueListenable<PlayerStatus>? status;

  @override
  Widget build(BuildContext context) {
    // Even leading wherever the row is drawn: the panel layer's text style leaves it proportional, which lifts the
    // UP line a point above 298's.
    final meta = TextStyle(
      fontSize: BiliMetrics.sheetMetaText,
      height: BiliMetrics.sheetLineHeight,
      leadingDistribution: TextLeadingDistribution.even,
      color: inks.meta,
    );
    final note = this.note;
    final titleStyle = TextStyle(
      fontSize: BiliMetrics.sheetEpisodeTitleText,
      height: BiliMetrics.sheetEpisodeTitleLine / BiliMetrics.sheetEpisodeTitleText,
      color: playing ? inks.playing : inks.text,
    );
    final onMore = this.onMore;
    return Semantics(
      button: true,
      selected: playing,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: _RowBox(
          rule: divider ? inks.rule : null,
          child: Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: BiliMetrics.sheetCoverGap,
                children: [
                  _QueueCover(item: item, progressInk: inks.progress, picture: cover),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: textRight),
                      child: SizedBox(
                        height: BiliMetrics.sheetCoverHeight,
                        child: Stack(
                          children: [
                            Positioned(
                              top: BiliMetrics.sheetEpisodeTitleTop,
                              left: 0,
                              right: 0,
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    if (playing)
                                      WidgetSpan(
                                        alignment: PlaceholderAlignment.aboveBaseline,
                                        baseline: TextBaseline.alphabetic,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            left: QueueTheme.barsLead,
                                            right: QueueTheme.barsGap,
                                            bottom: QueueTheme.barsLift,
                                          ),
                                          // The bars draw 30 frames a second; the rest of the list draws none.
                                          child: RepaintBoundary(
                                            key: const ValueKey('queue-row-bars'),
                                            child: _Bars(color: inks.bars, status: status),
                                          ),
                                        ),
                                      ),
                                    TextSpan(text: item.title),
                                  ],
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: titleStyle,
                                strutStyle: BiliFonts.strutOf(context, titleStyle),
                              ),
                            ),
                            if (item.ownerName.isNotEmpty)
                              _line(
                                QueueTheme.upCentre,
                                Row(
                                  children: [
                                    const SizedBox(width: BiliMetrics.sheetCountLead),
                                    Image.asset(
                                      QueueTheme.upAsset,
                                      width: QueueTheme.upWidth,
                                      height: QueueTheme.upHeight,
                                      color: inks.up,
                                      colorBlendMode: BlendMode.srcIn,
                                      excludeFromSemantics: true,
                                    ),
                                    const SizedBox(width: QueueTheme.upGap),
                                    Flexible(
                                      child: Text(
                                        item.ownerName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: meta,
                                        strutStyle: BiliFonts.strutOf(context, meta),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            _line(
                              BiliMetrics.sheetCountsCentre,
                              note != null
                                  ? Text(
                                      note,
                                      key: const ValueKey('queue-row-note'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: meta.copyWith(color: noteInk),
                                      strutStyle: BiliFonts.strutOf(context, meta),
                                    )
                                  : Row(
                                      children: [
                                        const SizedBox(width: BiliMetrics.sheetCountLead),
                                        PanelGlyph(PanelGlyphKind.views, color: inks.meta),
                                        const SizedBox(width: BiliMetrics.sheetCountGap),
                                        Text(CountFormat.short(item.views ?? 0), style: meta),
                                        if (danmaku) ...[
                                          const SizedBox(width: BiliMetrics.sheetCountSpacing),
                                          PanelGlyph(PanelGlyphKind.danmaku, color: inks.meta),
                                          const SizedBox(width: BiliMetrics.sheetCountGap),
                                          Text(CountFormat.short(item.danmaku ?? 0), style: meta),
                                        ],
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (onMore != null)
                Positioned(
                  right: QueueTheme.moreRight - QueueTheme.buttonTouch / 2,
                  top: BiliMetrics.sheetCountsCentre - QueueTheme.buttonTouch / 2,
                  width: QueueTheme.buttonTouch,
                  height: QueueTheme.buttonTouch,
                  child: Semantics(
                    button: true,
                    label: '更多',
                    onTap: onMore,
                    excludeSemantics: true,
                    child: GestureDetector(
                      key: ValueKey('queue-row-more-${item.bvid}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: onMore,
                      child: CustomPaint(painter: _MorePainter(QueueTheme.moreInk)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// A line of text centred [centre] below the cover's top.
  static Widget _line(double centre, Widget child) => Positioned(
    left: 0,
    right: 0,
    top: centre - BiliMetrics.sheetMetaLine / 2,
    height: BiliMetrics.sheetMetaLine,
    child: Align(alignment: Alignment.centerLeft, child: child),
  );
}

/// A row's box, [QueueTheme.rowExtent] tall from the gutter: the hairline in [rule] along its top, then the row's pad
/// before [child].
class _RowBox extends StatelessWidget {
  const _RowBox({required this.rule, required this.child});

  final Color? rule;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    height: QueueTheme.rowExtent,
    margin: const EdgeInsets.only(left: BiliMetrics.gutter),
    child: _RuleOver(
      rule: rule,
      child: Padding(
        padding: const EdgeInsets.only(top: BiliMetrics.panelHairline + BiliMetrics.sheetRowPad),
        child: child,
      ),
    ),
  );
}

/// A row's hairline over [child], on a whole device pixel. A row starts wherever the player's height and the scroll
/// leave it (296's half a pixel down at 3×), where a third of a point blurs over two pixels.
class _RuleOver extends SingleChildRenderObjectWidget {
  const _RuleOver({required this.rule, super.child});

  /// Without it, no line.
  final Color? rule;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRuleOver(rule);

  @override
  void updateRenderObject(BuildContext context, _RenderRuleOver renderObject) => renderObject.rule = rule;
}

class _RenderRuleOver extends RenderProxyBox {
  _RenderRuleOver(this._rule);

  Color? _rule;
  set rule(Color? value) {
    if (value == _rule) return;
    if ((value == null) != (_rule == null)) markNeedsCompositingBitsUpdate();
    _rule = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _rule != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final rule = _rule;
    if (rule == null) {
      layer = null;
    } else {
      final snap = layer as _PixelSnapLayer? ?? _PixelSnapLayer();
      snap.offset = offset;
      context.pushLayer(
        snap,
        (context, offset) =>
            context.canvas.drawRect(offset & Size(size.width, BiliMetrics.panelHairline), Paint()..color = rule),
        Offset.zero,
      );
      layer = snap;
    }
    super.paint(context, offset);
  }
}

/// Moves what it holds up or down by at most half a device pixel, so its top lands on a whole one. It works this out
/// each frame it's composited, not when the row paints: the list keeps a row's picture while the sheet rises or the
/// list scrolls, so a row painted on the way would keep a stale shift.
class _PixelSnapLayer extends ContainerLayer {
  /// Set while painting; the layer is added to every frame, so a change needs no mark.
  Offset offset = Offset.zero;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void applyTransform(Layer? child, Matrix4 transform) => transform.translateByDouble(offset.dx, offset.dy, 0, 1);

  @override
  void addToScene(ui.SceneBuilder builder) {
    engineLayer = builder.pushOffset(offset.dx, offset.dy + _shift(), oldLayer: engineLayer as ui.OffsetEngineLayer?);
    addChildrenToScene(builder);
    builder.pop();
  }

  /// How far down (in points; up is negative) the top goes to land on a pixel boundary, through every layer above.
  double _shift() {
    final chain = <ContainerLayer>[this];
    for (var parent = this.parent; parent != null; parent = parent.parent) {
      chain.add(parent);
    }
    final transform = Matrix4.identity();
    for (var i = chain.length - 1; i > 0; i--) {
      chain[i].applyTransform(chain[i - 1], transform);
    }
    transform.translateByDouble(offset.dx, offset.dy, 0, 1);
    final scale = transform.entry(1, 1);
    // Turned or skewed, there is no row of pixels to land on.
    if (scale <= 0 || transform.entry(1, 0) != 0 || transform.entry(0, 1) != 0) return 0;
    final y = transform.entry(1, 3);
    // An exact half, as in 296, goes up: the official line sits on the upper of the two pixels.
    return ((y - _halfBias).roundToDouble() - y) / scale;
  }

  static const _halfBias = 1e-3;
}

class _QueueCover extends StatelessWidget {
  const _QueueCover({required this.item, required this.progressInk, this.picture});

  final QueueItem item;
  final Color progressInk;
  final Widget? picture;

  /// The share of the video watched: all of it at -1, nothing without a duration.
  static double? watched(QueueItem item) {
    final progress = item.progress;
    final duration = item.duration;
    if (progress == null || progress == 0) return null;
    if (progress < 0) return 1;
    if (duration == null || duration <= 0) return null;
    return (progress / duration).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final duration = item.duration;
    final share = watched(item);
    return SizedBox(
      width: BiliMetrics.sheetCoverWidth,
      height: BiliMetrics.sheetCoverHeight,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(BiliMetrics.cardRadius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            picture ??
                RemoteImage(
                  item.cover,
                  size: const Size(BiliMetrics.sheetCoverWidth, BiliMetrics.sheetCoverHeight),
                  cover: true,
                ),
            if (duration != null && duration > 0)
              Positioned(
                right: BiliMetrics.sheetBadgeInsetX,
                bottom: BiliMetrics.sheetBadgeInsetY,
                height: QueueTheme.badgeHeight,
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: QueueTheme.badgePad),
                  decoration: BoxDecoration(
                    color: BiliColors.coverShade,
                    borderRadius: BorderRadius.circular(BiliMetrics.sheetBadgeRadius),
                  ),
                  child: Text(
                    TimeFormat.clock(duration.toDouble()),
                    style: const TextStyle(fontSize: BiliMetrics.sheetBadgeText, height: 1, color: BiliColors.onCover),
                  ),
                ),
              ),
            if (share != null)
              Positioned(
                key: const ValueKey('queue-row-progress'),
                left: 0,
                right: 0,
                bottom: 0,
                height: QueueTheme.progressHeight,
                child: ColoredBox(
                  color: QueueTheme.progressTrack,
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: share,
                    child: ColoredBox(color: progressInk),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The playing row's bars, held still while [status] says the player isn't playing.
class _Bars extends StatelessWidget {
  const _Bars({required this.color, required this.status});

  final Color color;
  final ValueListenable<PlayerStatus>? status;

  @override
  Widget build(BuildContext context) {
    final bars = PlayingBars.standing(
      color: color,
      height: QueueTheme.barsHeight,
      pitch: QueueTheme.barPitch,
      barWidth: QueueTheme.barWidth,
    );
    final status = this.status;
    if (status == null) return bars;
    return ValueListenableBuilder<PlayerStatus>(
      valueListenable: status,
      // The bars hold still where animations are off.
      builder: (context, value, child) => value == PlayerStatus.playing
          ? child!
          : MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
      child: bars,
    );
  }
}

/// ⋮, centred in its touch box.
class _MorePainter extends CustomPainter {
  const _MorePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final paint = Paint()..color = color;
    for (final step in const [-1, 0, 1]) {
      canvas.drawCircle(centre.translate(0, step * QueueTheme.morePitch), QueueTheme.moreDot / 2, paint);
    }
  }

  @override
  bool shouldRepaint(_MorePainter oldDelegate) => oldDelegate.color != color;
}

/// The end of the list: 内容到底啦 under the last row (296, 298), the small spinner while a page is on its way, after
/// a failed page the app's 加载失败，点击重试, a tap asking for that page once, and 搜索's 加载更多 where only the user
/// asks on (past a page that added nothing, or before 倒序's or 随机's next run).
class QueueFooter extends StatelessWidget {
  const QueueFooter({super.key, required this.queue, required this.ink, required this.link, this.spinner});

  final PlayQueue queue;
  final Color ink;
  final Color link;

  /// What shows while a page is on its way.
  final Widget? spinner;

  @override
  Widget build(BuildContext context) {
    if (!queue.loading && !queue.failed && !queue.hasMore) return QueueEnd(ink: ink);
    final style = QueueEnd.style(ink);
    return SizedBox(
      height: QueueEnd.height,
      child: queue.failed && !queue.loading
          ? Semantics(
              button: true,
              label: '加载失败，点击重试',
              onTap: _retry,
              excludeSemantics: true,
              child: GestureDetector(
                key: const ValueKey('queue-retry'),
                behavior: HitTestBehavior.opaque,
                onTap: _retry,
                child: Center(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: '加载失败，'),
                        TextSpan(
                          text: '点击重试',
                          style: TextStyle(color: link),
                        ),
                      ],
                    ),
                    style: style,
                  ),
                ),
              ),
            )
          : queue.loading
          ? Center(child: spinner)
          : queue.stalled || queue.order != QueueOrder.forward
          ? Semantics(
              button: true,
              label: '加载更多',
              onTap: _loadMore,
              excludeSemantics: true,
              child: GestureDetector(
                key: const ValueKey('queue-load-more'),
                behavior: HitTestBehavior.opaque,
                onTap: _loadMore,
                child: Center(
                  child: Text('加载更多', style: style.copyWith(color: link)),
                ),
              ),
            )
          : null,
    );
  }

  void _retry() => unawaited(queue.retry());

  void _loadMore() => unawaited(queue.loadMore());
}

/// 内容到底啦 in [QueueFooter]'s box, under a list with nothing more to come.
class QueueEnd extends StatelessWidget {
  const QueueEnd({super.key, required this.ink});

  final Color ink;

  static const height = 2 * (QueueTheme.footerCentre - BiliMetrics.sheetRowPad);

  static TextStyle style(Color ink) =>
      TextStyle(fontSize: BiliMetrics.sheetFooterText, height: BiliMetrics.sheetLineHeight, color: ink);

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Center(
      child: Text('内容到底啦', key: const ValueKey('queue-end'), style: style(ink)),
    ),
  );
}

/// The order control's glyph: 正序 and 倒序 share the sort lines, their arrow pointing down (296) or up (304); 随机
/// has the icon font's shuffle.
class QueueOrderGlyph extends StatelessWidget {
  const QueueOrderGlyph({super.key, required this.order, required this.color});

  final QueueOrder order;
  final Color color;

  @override
  Widget build(BuildContext context) => switch (order) {
    QueueOrder.forward => PanelGlyph(PanelGlyphKind.order, key: const ValueKey('queue-order-forward'), color: color),
    QueueOrder.reverse => PanelGlyph(
      PanelGlyphKind.reverseOrder,
      key: const ValueKey('queue-order-reverse'),
      color: color,
    ),
    QueueOrder.shuffle => Image.asset(
      QueueTheme.shuffleAsset,
      key: const ValueKey('queue-order-shuffle'),
      width: BiliMetrics.sheetOrderGlyphWidth,
      color: color,
      colorBlendMode: BlendMode.srcIn,
      excludeFromSemantics: true,
    ),
  };
}

/// The next order a tap on the control turns to: 正序, 倒序, 随机, then 正序 again.
QueueOrder nextQueueOrder(QueueOrder order) => QueueOrder.values[(order.index + 1) % QueueOrder.values.length];
