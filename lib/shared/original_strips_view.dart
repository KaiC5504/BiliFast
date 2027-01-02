import 'dart:async';
import 'dart:math' as math;

import 'package:bili_core/api.dart' show BiliClient, CommentPicture;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'original_strips.dart';
import 'remote_image.dart';

/// Draws the strips there are, each over its own rows.
class PictureStripsPainter extends CustomPainter {
  PictureStripsPainter(this.strips) : super(repaint: strips);

  final PictureStripSet strips;

  @override
  void paint(Canvas canvas, Size size) {
    final plan = strips.plan;
    final row = size.height / plan.height;
    // Neighbours share an edge that seldom falls on a whole pixel: smoothed, both would let what is under show there.
    final paint = Paint()
      ..isAntiAlias = false
      ..filterQuality = FilterQuality.medium;
    for (final MapEntry(key: index, value: image) in strips.images.entries) {
      final drawn = plan.drawn(index);
      final asked = plan.asked(index);
      final scale = image.height / (asked.bottom - asked.top);
      canvas.drawImageRect(
        image,
        Rect.fromLTRB(0, (drawn.top - asked.top) * scale, image.width.toDouble(), (drawn.bottom - asked.top) * scale),
        Rect.fromLTRB(0, drawn.top * row, size.width, drawn.bottom * row),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(PictureStripsPainter oldDelegate) => !identical(oldDelegate.strips, strips);
}

/// The rows no strip covers, so what is under doesn't show through a transparent picture.
class UncoveredRows extends CustomClipper<Path> {
  UncoveredRows(this.strips) : super(reclip: strips);

  final PictureStripSet strips;

  @override
  Path getClip(Size size) {
    final plan = strips.plan;
    final row = size.height / plan.height;
    final path = Path();
    var from = 0;
    void gap(int to) {
      if (to > from) path.addRect(Rect.fromLTRB(0, from * row, size.width, to * row));
    }

    for (final index in strips.images.keys.toList()..sort()) {
      final (:top, :bottom) = plan.drawn(index);
      gap(top);
      from = bottom;
    }
    gap(plan.height);
    return path;
  }

  @override
  bool shouldReclip(UncoveredRows oldClipper) => !identical(oldClipper.strips, strips);
}

/// A long [picture] at the screen's width, drawn as strips because whole it would be taller than a WebP can be; for
/// the full width and height of the picture in a viewer of [box]. [under] shows wherever a strip is not there. One the
/// CDN can't cut is drawn whole, as large as one WebP can be.
class PictureStrips extends StatefulWidget {
  const PictureStrips({
    super.key,
    required this.picture,
    required this.box,
    required this.transform,
    required this.under,
    this.onSettled,
  });

  final CommentPicture picture;

  /// The viewer's size.
  final Size box;

  /// The viewer's zoom and scroll.
  final ValueListenable<Matrix4> transform;
  final Widget under;

  /// Called once the strips first on screen are there (true), or the picture could not be had (false); and again (true)
  /// when one comes on screen after all.
  final ValueChanged<bool>? onSettled;

  /// Whether [picture] scaled to [pixelWidth] is too tall for the CDN's one WebP.
  static bool needed(CommentPicture picture, {required double pixelWidth}) {
    final plan = StripPlan.scaled(picture, pixelWidth: pixelWidth);
    return plan != null && plan.height > longestWebp;
  }

  /// The whole of [picture] in one WebP no wider than [plan], for one that can't be cut. Both sides are given, and the
  /// CDN fits the picture inside them, as the shape Bilibili told may not be its own.
  @visibleForTesting
  static String wholeAddress(CommentPicture picture, StripPlan plan) {
    final budget = math.sqrt(pictureBudget / (plan.width * plan.height * 4));
    final scale = [1.0, budget, longestWebp / plan.height].reduce(math.min);
    final width = math.max((plan.width * scale).floor(), 1);
    final height = math.max((plan.height * scale).floor(), 1);
    return suffixedImageUrl(picture.url, '@${width}w_${height}h.webp');
  }

  @override
  State<PictureStrips> createState() => _PictureStripsState();
}

class _PictureStripsState extends State<PictureStrips> {
  StripPlan? _planned;
  PictureStripSet? _strips;
  bool? _settled;

  /// Whether the CDN turned out unable to cut it, and the picture drawn in the strips' place once it is there.
  bool _uncut = false;
  StoredNetworkImage? _whole;

  /// The original's strips drawn over these.
  PictureStripSet? _over;

  @override
  void initState() {
    super.initState();
    widget.transform.addListener(_look);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final over = context.dependOnInheritedWidgetOfExactType<_Under>()?.strips;
    if (!identical(_over, over)) {
      _over?.removeListener(_look);
      _over = over?..addListener(_look);
    }
    _plan();
  }

  @override
  void didUpdateWidget(PictureStrips oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.transform, widget.transform)) {
      oldWidget.transform.removeListener(_look);
      widget.transform.addListener(_look);
    }
    if (oldWidget.picture.url != widget.picture.url) {
      _uncut = false;
      _whole = null;
    }
    _plan();
  }

  @override
  void dispose() {
    widget.transform.removeListener(_look);
    _over?.removeListener(_look);
    _strips?.dispose();
    super.dispose();
  }

  void _plan() {
    final pixelWidth = widget.box.width * MediaQuery.devicePixelRatioOf(context);
    final plan = StripPlan.scaled(widget.picture, pixelWidth: pixelWidth);
    if (_planned != plan) {
      _planned = plan;
      _settled = null;
      _strips?.dispose();
      _strips = null;
      if (plan != null) _uncut ? unawaited(_drawWhole(plan)) : _cutInto(plan);
    }
    _look();
  }

  void _cutInto(StripPlan plan) {
    final strips = _strips = PictureStripSet(plan);
    strips.addListener(_cameAfterAll);
    strips.arrived.then((shown) {
      if (!mounted || !identical(_strips, strips)) return;
      if (shown || !strips.uncuttable) return _settle(shown);
      setState(() {
        _uncut = true;
        _strips = null;
      });
      strips.dispose();
      unawaited(_drawWhole(plan));
    });
  }

  Future<void> _drawWhole(StripPlan plan) async {
    final address = PictureStrips.wholeAddress(widget.picture, plan);
    final image = StoredNetworkImage(address, headers: BiliClient.mediaHeaders, still: false);
    var came = true;
    await precacheImage(
      image,
      context,
      onError: (error, _) {
        came = false;
        logOriginalFailure(address, error);
      },
    );
    if (!mounted || _planned != plan) return;
    if (came) setState(() => _whole = image);
    _settle(came || _whole != null);
  }

  void _settle(bool shown) {
    _settled = shown;
    widget.onSettled?.call(shown);
  }

  void _look() {
    final sight = (
      box: widget.box,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      transform: widget.transform.value,
    );
    // Out of sight, they would take as much again as the original's.
    if (_over?.covers(sight) ?? false) return _strips?.rest();
    _strips?.show(sight);
    _cameAfterAll();
  }

  /// Strips fetched ahead don't count until they are scrolled to.
  void _cameAfterAll() {
    if (_settled != false || !(_strips?.drawnOnScreen ?? false)) return;
    // A look can come while the viewer builds, when it can't be told.
    scheduleMicrotask(() {
      if (mounted && _settled == false) _settle(true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final whole = _whole;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Out of sight rather than gone, so what is under keeps its state: a see-through picture would show it.
        Offstage(
          offstage: whole != null,
          child: StripsOver(strips: _strips, under: widget.under),
        ),
        if (whole != null) Image(image: whole, fit: BoxFit.contain, gaplessPlayback: true, excludeFromSemantics: true),
      ],
    );
  }
}

/// [strips] over [under], which keeps its state whether there are any or not.
class StripsOver extends StatelessWidget {
  const StripsOver({super.key, required this.strips, required this.under});

  final PictureStripSet? strips;
  final Widget under;

  @override
  Widget build(BuildContext context) {
    final strips = this.strips;
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipPath(
          clipper: strips == null ? null : UncoveredRows(strips),
          clipBehavior: strips == null ? Clip.none : Clip.hardEdge,
          child: _Under(strips: strips, child: under),
        ),
        if (strips != null) CustomPaint(painter: PictureStripsPainter(strips)),
      ],
    );
  }
}

/// Tells what [StripsOver] has under its strips which those are.
class _Under extends InheritedWidget {
  const _Under({required this.strips, required super.child});

  final PictureStripSet? strips;

  @override
  bool updateShouldNotify(_Under oldWidget) => !identical(oldWidget.strips, strips);
}
