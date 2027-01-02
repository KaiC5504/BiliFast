import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:bili_core/api.dart' hide RichText;
import 'package:bili_core/devlog.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter/widgets.dart';

import '../app/form_factor.dart';
import '../shared/original_picture.dart';
import '../shared/original_strips.dart' show StripPlan;
import '../shared/remote_image.dart';
import '../shared/theme.dart';
import '../shared/toast.dart';
import 'comment_row.dart' show CommentPictures;
import 'picture_sheet.dart';
import 'picture_viewer_row.dart';

/// A comment's pictures over the whole box it is given: swipe sideways between them, pinch to zoom, tap or swipe up or
/// down to close. Its row on top has 查看原图 and ⋮.
class PictureViewer extends StatefulWidget {
  const PictureViewer({
    super.key,
    required this.pictures,
    required this.initialIndex,
    required this.sheetOpen,
    required this.onClose,
    this.original = offeredOriginal,
  });

  final List<CommentPicture> pictures;
  final int initialIndex;

  /// Whether ⋮'s sheet is up. The host's, whose back closes the sheet before the viewer.
  final ValueNotifier<bool> sheetOpen;
  final VoidCallback onClose;

  /// A picture's original, or null for one shown as it is stored already. The viewer disposes it.
  final OriginalPicture? Function(CommentPicture picture) original;

  static OriginalPicture? offeredOriginal(CommentPicture picture) =>
      OriginalPicture.offered(picture) ? OriginalPicture(picture) : null;

  @override
  State<PictureViewer> createState() => _PictureViewerState();
}

class _PictureViewerState extends State<PictureViewer> with SingleTickerProviderStateMixin {
  late int _index = _start;
  late final _pages = PageController(initialPage: _index);

  /// A zoomed picture pans under the finger instead of paging.
  bool _zoomed = false;

  /// How far a vertical swipe has carried the picture.
  Offset _thrown = Offset.zero;
  Offset _grabbedAt = Offset.zero;
  late final _throw = AnimationController(vsync: this)..addListener(_throwStep);
  final _throwPath = Tween<Offset>();
  CurvedAnimation? _throwCurve;
  bool _thrownAway = false;

  /// The box last laid out, which a turn of the screen changes.
  Size? _box;

  /// By place in the list, made as each picture is first shown: they outlive the pages swiped away.
  final _originals = <int, OriginalPicture?>{};

  OriginalPicture? _originalAt(int index) =>
      _originals.putIfAbsent(index, () => widget.original(widget.pictures[index]));

  int get _start => widget.pictures.isEmpty ? 0 : widget.initialIndex.clamp(0, widget.pictures.length - 1);

  @override
  void didUpdateWidget(PictureViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(oldWidget.pictures, widget.pictures) && oldWidget.initialIndex == widget.initialIndex) return;
    _index = _start;
    _zoomed = false;
    _throw.stop();
    _thrown = Offset.zero;
    _thrownAway = false;
    if (_pages.hasClients) _pages.jumpToPage(_index);
    if (listEquals(oldWidget.pictures, widget.pictures)) return;
    final old = _originals.values.toList();
    _originals.clear();
    final sheetOpen = widget.sheetOpen;
    // Once this frame has let go of the old pictures, and the sheet's other listeners can rebuild.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final original in old) {
        original?.dispose();
      }
      if (mounted) sheetOpen.value = false;
    });
  }

  @override
  void dispose() {
    _throwCurve?.dispose();
    _throw.dispose();
    _pages.dispose();
    for (final original in _originals.values) {
      original?.dispose();
    }
    super.dispose();
  }

  /// Each picture starts again in the new box, so no zoom or half swipe is left; one already thrown away still closes.
  void _boxChanged() {
    _zoomed = false;
    if (_thrownAway) return;
    _throw.stop();
    _thrown = Offset.zero;
  }

  void _throwStep() {
    final curve = _throwCurve;
    if (curve != null) setState(() => _thrown = _throwPath.evaluate(curve));
  }

  void _grab(DragStartDetails details) {
    _throw.stop();
    _grabbedAt = details.globalPosition - _thrown;
  }

  void _carry(DragUpdateDetails details) => setState(() => _thrown = details.globalPosition - _grabbedAt);

  void _letGo(DragEndDetails details) {
    final flick = details.velocity.pixelsPerSecond.dy;
    final away =
        _thrown.dy.abs() > CommentTextTheme.viewerThrowCommit ||
        (flick.abs() > CommentTextTheme.viewerThrowFlick && (_thrown.dy == 0 || flick.sign == _thrown.dy.sign));
    if (!away) {
      _settleBack();
      return;
    }
    _thrownAway = true;
    final direction = (_thrown.dy == 0 ? flick : _thrown.dy).sign;
    final end = Offset(_thrown.dx, direction * (context.size?.height ?? 0));
    _settle(end, CommentTextTheme.viewerThrowAway, Curves.easeIn).whenComplete(() {
      if (mounted) widget.onClose();
    });
  }

  void _settleBack() => _settle(Offset.zero, CommentTextTheme.viewerThrowBack, Curves.easeOutCubic);

  Future<void> _settle(Offset end, Duration duration, Curve curve) {
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _thrown = end);
      return Future.value();
    }
    _throwPath
      ..begin = _thrown
      ..end = end;
    _throwCurve?.dispose();
    _throwCurve = CurvedAnimation(parent: _throw, curve: curve);
    _throw.duration = duration;
    return _throw.forward(from: 0).orCancel.catchError((Object _) {});
  }

  Future<void> _loadOriginal(int index) async {
    final original = _originals[index];
    final box = _box;
    if (original == null || box == null || original.stage != OriginalStage.idle) return;
    final loaded = await original.load(
      box: box,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      long: isLongPicture(original.picture, box, pad: FormFactor.of(context).isPad),
    );
    if (!loaded && mounted && identical(_originals[index], original)) showToast(context, '加载失败');
  }

  void _openSheet() {
    if (!_thrownAway) widget.sheetOpen.value = true;
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) => _viewer(context, constraints.biggest));

  Widget _viewer(BuildContext context, Size box) {
    if (_box != box) {
      if (_box != null) _boxChanged();
      _box = box;
    }
    final pictures = widget.pictures;
    final still = MediaQuery.disableAnimationsOf(context);
    final thrown = box.height <= 0
        ? 0.0
        : (_thrown.dy.abs() / (box.height * CommentTextTheme.viewerThrowFade)).clamp(0.0, 1.0);
    final pad = FormFactor.of(context).isPad;
    // A long picture's vertical drags scroll it, so only a tap closes it.
    final throwable =
        !_zoomed && !_thrownAway && pictures.isNotEmpty && !isLongPicture(pictures[_index], box, pad: pad);
    // Light on the black, whatever the page under it has: a post's is dark by day.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: BlockSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: still ? 1 : 0, end: 1),
          duration: CommentTextTheme.viewerFadeIn,
          curve: Curves.easeOut,
          builder: (context, opacity, child) => Opacity(opacity: opacity, child: child),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: widget.sheetOpen,
                builder: (context, open, child) => AbsorbPointer(
                  absorbing: open,
                  child: ExcludeSemantics(excluding: open, child: child),
                ),
                child: GestureDetector(
                  // VoiceOver closes with 关闭; a swipe there would read as a scroll.
                  excludeFromSemantics: true,
                  onVerticalDragStart: throwable ? _grab : null,
                  onVerticalDragUpdate: throwable ? _carry : null,
                  onVerticalDragEnd: throwable ? _letGo : null,
                  onVerticalDragCancel: throwable ? _settleBack : null,
                  child: ColoredBox(
                    color: CommentTextTheme.viewerBackground.withValues(alpha: 1 - thrown),
                    child: Stack(
                      fit: StackFit.expand,
                      children: _layers(box, pad: pad, thrown: thrown),
                    ),
                  ),
                ),
              ),
              if (pictures.isNotEmpty) PictureSheet(open: widget.sheetOpen, picture: pictures[_index]),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _layers(Size box, {required bool pad, required double thrown}) {
    final pictures = widget.pictures;
    return [
      Transform.translate(
        key: const ValueKey('picture-thrown'),
        offset: _thrown,
        child: Transform.scale(
          key: const ValueKey('picture-shrunk'),
          scale: lerpDouble(1, CommentTextTheme.viewerThrownScale, thrown),
          child: PageView.builder(
            controller: _pages,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
            itemCount: pictures.length,
            onPageChanged: (index) => setState(() => _index = index),
            itemBuilder: (context, index) => _PicturePage(
              key: ValueKey((index, pictures[index].url)),
              picture: pictures[index],
              original: _originalAt(index),
              box: box,
              pad: pad,
              label: '图片 ${index + 1}/${pictures.length}',
              onClose: widget.onClose,
              onZoomChanged: (zoomed) => setState(() => _zoomed = zoomed),
            ),
          ),
        ),
      ),
      if (pictures.isEmpty)
        GestureDetector(behavior: HitTestBehavior.opaque, excludeFromSemantics: true, onTap: widget.onClose),
      Positioned(
        top: MediaQuery.paddingOf(context).top,
        left: 0,
        right: 0,
        child: Transform.translate(
          key: const ValueKey('picture-row-thrown'),
          offset: Offset(0, -_thrown.dy.abs() * CommentTextTheme.viewerRowThrow),
          child: PictureViewerRow(
            index: _index,
            count: pictures.length,
            original: pictures.isEmpty ? null : _originalAt(_index),
            onClose: widget.onClose,
            onOriginal: () => unawaited(_loadOriginal(_index)),
            onMore: _openSheet,
          ),
        ),
      ),
    ];
  }
}

class _PicturePage extends StatefulWidget {
  const _PicturePage({
    super.key,
    required this.picture,
    required this.original,
    required this.box,
    required this.pad,
    required this.label,
    required this.onClose,
    required this.onZoomChanged,
  });

  final CommentPicture picture;
  final OriginalPicture? original;

  /// The viewer's size.
  final Size box;
  final bool pad;
  final String label;
  final VoidCallback onClose;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_PicturePage> createState() => _PicturePageState();
}

class _PicturePageState extends State<_PicturePage> with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final _zoom = AnimationController(vsync: this, duration: CommentTextTheme.viewerZoomDuration);
  late final _zoomCurve = CurvedAnimation(parent: _zoom, curve: Curves.easeOutCubic);
  final _zoomTo = Matrix4Tween();
  Offset _doubleTapAt = Offset.zero;
  bool _zoomed = false;

  /// Keeps the picture loaded while the [InteractiveViewer] around it is replaced.
  final _image = GlobalKey();

  /// The cut of a picture too tall for one WebP, null for any other, and how its strips came in: null until the first
  /// have, or none could.
  StripPlan? _cut;
  bool? _stripsCame;

  bool get _long => isLongPicture(widget.picture, widget.box, pad: widget.pad);

  double get _contentHeight =>
      _long ? widget.box.width * widget.picture.height / widget.picture.width : widget.box.height;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_followZoom);
    _zoom.addListener(() => _transform.value = _zoomTo.evaluate(_zoomCurve));
  }

  /// In a new box the picture starts again at full size, a long one with the same share of its height above the screen.
  @override
  void didUpdateWidget(_PicturePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final was = oldWidget.box;
    if (was == widget.box) return;
    _zoom.stop();
    // Set first, so the listener has no change to report in the middle of a build: the viewer has reset its own.
    _zoomed = false;
    final wasLong = isLongPicture(oldWidget.picture, was, pad: oldWidget.pad);
    // Its shape gives a long picture's height per width, so the same share of one is the same share of the other.
    final top = _long && wasLong ? _transform.toScene(Offset.zero).dy * widget.box.width / was.width : 0.0;
    _transform.value = _scrolledTo(top);
  }

  Matrix4 _scrolledTo(double top) =>
      Matrix4.translationValues(0, -clampDouble(top, 0, math.max(0, _contentHeight - widget.box.height)), 0);

  @override
  void dispose() {
    _zoomCurve.dispose();
    _zoom.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _followZoom() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
    widget.onZoomChanged(zoomed);
  }

  /// In around the tapped point, or back out to the whole width; a long picture stays scrolled where it was.
  void _toggleZoom() {
    const scale = CommentTextTheme.viewerDoubleTapScale;
    final point = _doubleTapAt;
    final Matrix4 end;
    if (_zoomed) {
      end = _scrolledTo(_transform.toScene(Offset.zero).dy);
    } else {
      end = Matrix4.identity()
        ..translateByDouble(point.dx, point.dy, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-point.dx, -point.dy, 0, 1)
        ..multiply(_transform.value);
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _transform.value = end;
      return;
    }
    _zoomTo
      ..begin = _transform.value
      ..end = end;
    _zoom.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final box = widget.box;
    final pixels = box * MediaQuery.devicePixelRatioOf(context);
    final picture = widget.picture;
    final long = _long;
    final inStrips = long && PictureStrips.needed(picture, pixelWidth: pixels.width);
    final cut = inStrips ? StripPlan.scaled(picture, pixelWidth: pixels.width) : null;
    if (cut != _cut) {
      // Another width brings other strips; one that leaves the picture at its own size keeps those there are.
      _cut = cut;
      _stripsCame = null;
    }
    final loading = _LoadingPicture(
      key: inStrips ? null : _image,
      address: inStrips ? null : viewerAddress(picture, pixels, long: long),
      failed: _stripsCame == false,
      loaded: _stripsCame ?? false,
      thumbnail: _thumbnail,
      firstScreen: long ? box.height : null,
    );
    final image = _withOriginal(
      inStrips
          ? PictureStrips(
              key: _image,
              picture: picture,
              box: box,
              transform: _transform,
              onSettled: (came) => setState(() => _stripsCame = came),
              under: loading,
            )
          : loading,
    );
    return Semantics(
      image: true,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onClose,
        onDoubleTapDown: (details) => _doubleTapAt = details.localPosition,
        onDoubleTap: () => _toggleZoom(),
        // A long picture sits full width from its top and scrolls under the finger, as the official app's.
        child: InteractiveViewer(
          // A new one for a new box: a scroll still gliding would go on to where it was headed in the old one.
          key: ValueKey(box),
          transformationController: _transform,
          constrained: !long,
          panEnabled: long || _zoomed,
          minScale: 1,
          maxScale: CommentTextTheme.viewerMaxScale,
          onInteractionStart: (_) => _zoom.stop(),
          child: long
              ? SizedBox(width: box.width, height: _contentHeight, child: image)
              : SizedBox.expand(child: image),
        ),
      ),
    );
  }

  /// Inside the [InteractiveViewer], which never hears of the swap: a pinch or a zoom goes on through it.
  Widget _withOriginal(Widget picture) {
    final original = widget.original;
    if (original == null) return picture;
    return OriginalPictureView(original: original, box: widget.box, long: _long, transform: _transform, under: picture);
  }

  /// The largest of the list's thumbnails already in the image cache, so it shows at once while the picture loads.
  /// The rows ask in 60 px steps, as [CommentPictures] builds them.
  late final StoredNetworkImage? _thumbnail = () {
    final cache = PaintingBinding.instance.imageCache;
    for (var width = _thumbnailWidest; width > 0; width -= 60) {
      final thumbnail = CommentPictures.thumbnailImage(widget.picture.url, width: width);
      if (cache.statusForKey(thumbnail.cacheKey).tracked) return thumbnail;
    }
    return null;
  }();

  static const _thumbnailWidest = 2400;
}

/// Taller than the [box]'s own shape: fitted inside it, such a picture would be a narrow strip. On the [pad], whose
/// screen is wide enough to show an ordinary photo whole, only one taller than a phone's screen is long, held either
/// way.
@visibleForTesting
bool isLongPicture(CommentPicture picture, Size box, {bool pad = false}) =>
    picture.width > 0 &&
    picture.height > 0 &&
    !box.isEmpty &&
    picture.height / picture.width > (pad ? _phoneShape : box.height / box.width);

/// The iPhone 17 Pro Max's height to its width.
const _phoneShape = 956 / 440;

/// The picture scaled by Bilibili's image CDN, never above its own size: fitted inside the viewer (`@…w_…h` with no
/// `c` keeps the whole picture), or for a [long] one by width alone so it can be read at full width.
@visibleForTesting
String viewerAddress(CommentPicture picture, Size pixels, {required bool long}) {
  final secure = cdnOriginalUrl(picture.url);
  if (secure == null || pixels.isEmpty) return secureImageUrl(picture.url);
  int side(double screen, double own) => (own > 0 ? math.min(screen, own) : screen).ceil();
  if (long) return '$secure@${side(pixels.width, picture.width)}w.webp';
  return '$secure@${side(pixels.width, picture.width)}w_${side(pixels.height, picture.height)}h.webp';
}

/// The picture fading in over the list's [thumbnail] and a spinner, or a picture glyph if it fails.
class _LoadingPicture extends StatelessWidget {
  const _LoadingPicture({
    super.key,
    required this.address,
    required this.thumbnail,
    required this.loaded,
    required this.failed,
    this.firstScreen,
  });

  /// Null for a picture drawn in strips over this, which then only waits for them as [loaded] and [failed] say.
  final String? address;
  final bool loaded;
  final bool failed;
  final StoredNetworkImage? thumbnail;

  /// A long picture's spinner and glyph sit in the middle of its first screenful, where the viewer opens.
  final double? firstScreen;

  Widget _centred(Widget child) {
    final height = firstScreen;
    if (height == null) return Center(child: child);
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        height: height,
        child: Center(child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final fade = still ? Duration.zero : CommentTextTheme.viewerCrossFade;
    final under = thumbnail;
    final address = this.address;
    if (address == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          if (under != null) _thumbnailImage(under),
          if (failed) _centred(const PictureFailedGlyph()) else if (!loaded) _centred(_spinner),
        ],
      );
    }
    return Image(
      image: StoredNetworkImage(address, headers: BiliClient.mediaHeaders, still: false),
      fit: BoxFit.contain,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, synchronous) {
        if (synchronous) return child;
        final loading = frame == null;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (under != null) AnimatedOpacity(opacity: loading ? 1 : 0, duration: fade, child: _thumbnailImage(under)),
            AnimatedOpacity(opacity: loading ? 0 : 1, duration: fade, curve: Curves.easeOut, child: child),
            if (loading) _centred(_spinner),
          ],
        );
      },
      errorBuilder: (context, error, stack) {
        _logFailure(address, error);
        return _centred(const PictureFailedGlyph());
      },
    );
  }

  static const _spinner = CupertinoActivityIndicator(
    color: CommentTextTheme.viewerText,
    radius: CommentTextTheme.viewerSpinnerRadius,
  );

  static Widget _thumbnailImage(StoredNetworkImage thumbnail) => Image(
    image: thumbnail,
    fit: BoxFit.contain,
    gaplessPlayback: true,
    errorBuilder: (context, error, stack) => const SizedBox.shrink(),
  );

  /// Once per host and kind of failure, as [RemoteImage] logs; the address itself stays out of the log.
  static final _logged = <String>{};

  void _logFailure(String address, Object error) {
    final host = Uri.tryParse(address)?.host ?? '';
    final kind = pictureFailure(error);
    if (!_logged.add('$host $kind')) return;
    Logger.shared.warn(LogCategory.ui, 'comment picture failed', {'host': host, 'error': kind});
  }
}

/// A framed landscape: a picture that could not load.
class PictureFailedGlyph extends StatelessWidget {
  const PictureFailedGlyph({super.key});

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: SizedBox.square(
      dimension: CommentTextTheme.viewerFailedGlyph,
      child: CustomPaint(painter: _PictureGlyphPainter()),
    ),
  );
}

class _PictureGlyphPainter extends CustomPainter {
  const _PictureGlyphPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = CommentTextTheme.viewerFailedGlyphStroke;
    final paint = Paint()
      ..color = CommentTextTheme.viewerFailedGlyphColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final w = size.width;
    final frame = Rect.fromLTRB(w * 0.08, w * 0.18, w * 0.92, w * 0.82);
    canvas.drawRRect(RRect.fromRectAndRadius(frame, Radius.circular(w * 0.08)), paint);
    canvas.drawCircle(Offset(w * 0.68, w * 0.36), w * 0.06, paint);
    canvas.drawPath(
      Path()
        ..moveTo(frame.left + stroke, w * 0.72)
        ..lineTo(w * 0.36, w * 0.46)
        ..lineTo(w * 0.56, w * 0.66)
        ..lineTo(w * 0.68, w * 0.56)
        ..lineTo(frame.right - stroke, w * 0.72),
      paint,
    );
  }

  @override
  bool shouldRepaint(_PictureGlyphPainter oldDelegate) => false;
}
