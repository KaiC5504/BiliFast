import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bili_core/api.dart' show BiliClient, CommentPicture;
import 'package:bili_core/devlog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'image_disk_cache.dart';
import 'remote_image.dart';
import 'theme.dart';

/// The most RGBA kept for a picture on screen.
const pictureBudget = 100 * 1024 * 1024;

/// The pixels a viewer of [width] points can show across at its largest zoom.
double sharpestWidth(double width, double devicePixelRatio) =>
    width * devicePixelRatio * CommentTextTheme.viewerMaxScale;

final _logged = <String>{};

/// Once per host and kind of failure; the address itself stays out of the log.
void logOriginalFailure(String address, Object error) {
  final host = Uri.tryParse(address)?.host ?? '';
  final kind = pictureFailure(error);
  if (kind == PictureDownloadException.calledOff || !_logged.add('$host $kind')) return;
  Logger.shared.warn(LogCategory.ui, 'original picture failed', {'host': host, 'error': kind});
}

@visibleForTesting
void forgetLoggedOriginals() => _logged.clear();

/// A very long picture cut by the CDN into full-width strips (`@{x}-{y}-{w}-{h}a`), which together are its every row.
@immutable
final class StripPlan {
  const StripPlan._(this._url, this._suffix, {required this.width, required this.height, required this.rows});

  /// The original's own pixels: a JPEG at quality 100 (56 dB against the original, where the CDN's WebP stops at 44),
  /// anything else as PNG, which loses nothing and keeps what is transparent. Null where the CDN can't cut it.
  static StripPlan? original(CommentPicture picture) {
    final url = cdnOriginalUrl(picture.url);
    final width = picture.width.round();
    final height = picture.height.round();
    if (url == null || width <= 0 || height <= 0) return null;
    final jpeg = RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(url);
    return StripPlan._(url, jpeg ? '_100q.jpg' : '.png', width: width, height: height, rows: _rowsAt(width));
  }

  /// The picture scaled to [pixelWidth], never above its own. The CDN scales first and cuts the scaled picture, whose
  /// height it rounds.
  static StripPlan? scaled(CommentPicture picture, {required double pixelWidth}) {
    final url = cdnOriginalUrl(picture.url);
    if (url == null || picture.width < 1 || picture.height < 1 || pixelWidth <= 0) return null;
    final width = math.min(pixelWidth, picture.width).ceil();
    final height = (picture.height * width / picture.width).round();
    return StripPlan._(url, '_${width}w.webp', width: width, height: math.max(height, 1), rows: _rowsAt(width));
  }

  static const _tallest = 4096;

  /// Rows a strip shares with each neighbour, so the smoothing where they meet has both sides' pixels.
  static const overlap = 2;

  /// A strip holds at most 4 million pixels (16 MB): smaller ones fit the budget more closely to what is on screen.
  static int _rowsAt(int width) => math.max(math.min(_tallest, (4 << 20) ~/ width) - 2 * overlap, 64);

  final String _url;
  final String _suffix;

  /// The whole picture's pixels.
  final int width;
  final int height;

  /// How many rows each strip draws; the last has what is left.
  final int rows;

  int get count => (height + rows - 1) ~/ rows;

  /// The rows strip [index] draws, [bottom] not included.
  ({int top, int bottom}) drawn(int index) => (top: index * rows, bottom: math.min((index + 1) * rows, height));

  /// The rows strip [index] is asked with: [drawn] and its [overlap].
  ({int top, int bottom}) asked(int index) {
    final (:top, :bottom) = drawn(index);
    return (top: math.max(top - overlap, 0), bottom: math.min(bottom + overlap, height));
  }

  String address(int index) {
    final (:top, :bottom) = asked(index);
    return '$_url@0-$top-$width-${bottom - top}a$_suffix';
  }

  @override
  bool operator ==(Object other) =>
      other is StripPlan &&
      other._url == _url &&
      other._suffix == _suffix &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(_url, _suffix, width, height);
}

/// What a viewer shows of a picture drawn at its full width: [box] is its size, [transform] its zoom and scroll.
typedef PictureSight = ({Size box, double devicePixelRatio, Matrix4 transform});

/// The strips of one picture near the part on screen: downloaded (or read from storage), decoded no larger than the
/// zoom shows, and let go once far away. Tells its listeners when what it can draw changes.
class PictureStripSet extends ChangeNotifier {
  PictureStripSet(this.plan, {this.onProgress});

  final StripPlan plan;

  /// Hears of any strip's download getting on.
  final VoidCallback? onProgress;

  final _strips = <int, _Strip>{};
  Set<int> _onScreen = const {};

  /// The halvings last asked for; far past any before the first look.
  int _halved = -2;
  final _arrived = Completer<bool>();
  bool _disposed = false;

  /// How often the strips' width is halved as they are decoded for what was last shown.
  @visibleForTesting
  int get halvings => _halved;

  /// True once every strip then on screen has been drawn or has failed and one of them can be drawn; false when none
  /// can.
  Future<bool> get arrived => _arrived.future;

  /// How much of the strips on screen is here.
  double get progress {
    if (_onScreen.isEmpty) return 0;
    return _onScreen.fold(0.0, (sum, index) => sum + (_strips[index]?.progress ?? 0)) / _onScreen.length;
  }

  /// The strips that can be drawn, by index.
  Map<int, ui.Image> get images => {for (final MapEntry(:key, :value) in _strips.entries) key: ?value.image};

  void show(PictureSight sight) {
    if (_disposed || sight.box.isEmpty) return;
    final scale = math.max(sight.transform.getMaxScaleOnAxis(), 0.01);
    final rowsPerPoint = plan.width / sight.box.width;
    final seen = math.min(sight.box.height / scale * rowsPerPoint, plan.height.toDouble());
    final top = (-sight.transform.storage[13] / scale * rowsPerPoint).clamp(0.0, plan.height - seen);
    final bottom = top + seen;

    final onScreen = _between(top, bottom);
    _onScreen = onScreen.toSet();
    final halvings = _halvings(sight.box.width * sight.devicePixelRatio * scale, onScreen);
    var bytes = 0;
    final kept = <int>{};
    bool keep(int index) {
      bytes += _bytesOf(index, halvings);
      if (bytes > pictureBudget && !_onScreen.contains(index)) return false;
      return kept.add(index);
    }

    onScreen.forEach(keep);
    int away(int index) {
      final (top: first, bottom: last) = plan.drawn(index);
      return math.max(first - bottom, top - last).ceil();
    }

    // A screenful either way is fetched; what was fetched stays for another, so a picture scrolled to and fro doesn't
    // decode its strips over and over.
    final near = _between(top - seen, bottom + seen).toSet();
    final others = {...near, ..._strips.keys.where((index) => away(index) < 2 * seen)}.difference(_onScreen).toList()
      ..sort((a, b) => away(a).compareTo(away(b)));
    for (final index in others) {
      if (!keep(index)) break;
    }

    final gone = _strips.keys.where((index) => !kept.contains(index)).toList();
    var dropped = false;
    for (final index in gone) {
      final strip = _strips.remove(index)!;
      dropped |= strip.image != null;
      strip.letGo();
    }
    for (final index in kept) {
      final strip = _strips.putIfAbsent(index, _Strip.new)..halvings = halvings;
      if (!strip.busy && !strip.failed && (strip.image == null || strip.held != halvings)) {
        strip.busy = true;
        unawaited(_bring(index, strip));
      }
    }
    if (dropped) notifyListeners();
    _settle();
  }

  List<int> _between(double top, double bottom) {
    final first = (top / plan.rows).floor().clamp(0, plan.count - 1);
    final last = ((bottom / plan.rows).ceil() - 1).clamp(first, plan.count - 1);
    return [for (var index = first; index <= last; index++) index];
  }

  /// How often the strips' width is halved as they are decoded: as often as [needed] pixels across allow, and until
  /// those on screen fit the budget.
  int _halvings(double needed, List<int> onScreen) {
    var halvings = 0;
    while (plan.width >> (halvings + 1) >= needed) {
      halvings += 1;
    }
    // A pinch resting where the size changes would decode every strip anew with each tremble.
    if (halvings == _halved + 1 && needed > (plan.width >> halvings) * 0.75) halvings = _halved;
    while (onScreen.fold(0, (sum, index) => sum + _bytesOf(index, halvings)) > pictureBudget) {
      halvings += 1;
    }
    return _halved = halvings;
  }

  int _bytesOf(int index, int halvings) {
    final (:top, :bottom) = plan.asked(index);
    return (plan.width >> halvings) * ((bottom - top) >> halvings) * 4;
  }

  Future<void> _bring(int index, _Strip strip) async {
    final address = plan.address(index);
    try {
      while (!strip.gone && (strip.image == null || strip.held != strip.halvings)) {
        final ask = strip.ask = ImageDiskCache.current.ask(
          address,
          headers: BiliClient.mediaHeaders,
          onProgress: (progress) {
            if (strip.gone || progress <= strip.progress) return;
            strip.progress = progress;
            onProgress?.call();
          },
        );
        final bytes = await ask.bytes;
        if (strip.gone) return;
        final halvings = strip.halvings;
        final ui.Image image;
        try {
          image = await _decode(index, bytes, halvings);
        } catch (_) {
          unawaited(ImageDiskCache.current.forget(address));
          rethrow;
        }
        if (strip.gone) {
          image.dispose();
          return;
        }
        strip
          ..image?.dispose()
          ..image = image
          ..held = halvings;
        notifyListeners();
      }
    } catch (error) {
      if (strip.gone) return;
      logOriginalFailure(address, error);
      // Tried again once it has been away.
      strip.failed = true;
    } finally {
      strip.busy = false;
    }
    _settle();
  }

  Future<ui.Image> _decode(int index, Uint8List bytes, int halvings) async {
    final (:top, :bottom) = plan.asked(index);
    var fits = false;
    final codec = await PaintingBinding.instance.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) {
        // The CDN cuts the picture as it really is, which the size Bilibili told may not be; its rounding of a scaled
        // one's height can differ by a row.
        fits = width == plan.width && (height - (bottom - top)).abs() <= 1;
        return halvings == 0
            ? const ui.TargetImageSize()
            : ui.TargetImageSize(width: math.max(width >> halvings, 1), height: math.max(height >> halvings, 1));
      },
    );
    try {
      if (!fits) throw const _WrongStrip();
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  void _settle() {
    if (_arrived.isCompleted || _onScreen.isEmpty) return;
    final strips = [for (final index in _onScreen) _strips[index]];
    if (strips.any((strip) => strip == null || (strip.image == null && !strip.failed))) return;
    _arrived.complete(strips.any((strip) => strip!.image != null));
  }

  @override
  void dispose() {
    _disposed = true;
    for (final strip in _strips.values) {
      strip.letGo();
    }
    _strips.clear();
    if (!_arrived.isCompleted) _arrived.complete(false);
    super.dispose();
  }
}

final class _WrongStrip implements Exception {
  const _WrongStrip();
}

final class _Strip {
  ui.Image? image;

  /// The halvings [image] was decoded with.
  int held = 0;

  /// The halvings wanted now.
  int halvings = 0;
  PictureAsk? ask;
  double progress = 0;
  bool busy = false;
  bool failed = false;
  bool gone = false;

  void letGo() {
    gone = true;
    ask?.cancel();
    image?.dispose();
    image = null;
  }
}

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
/// the full width and height of the picture in a viewer of [box]. [under] shows wherever a strip is not there.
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

  /// Called once the strips first on screen are there (true), or none of them could be had (false).
  final ValueChanged<bool>? onSettled;

  /// The tallest a WebP can be.
  static const _tallest = 16383;

  /// Whether [picture] scaled to [pixelWidth] is too tall for the CDN's one WebP.
  static bool needed(CommentPicture picture, {required double pixelWidth}) {
    final plan = StripPlan.scaled(picture, pixelWidth: pixelWidth);
    return plan != null && plan.height > _tallest;
  }

  @override
  State<PictureStrips> createState() => _PictureStripsState();
}

class _PictureStripsState extends State<PictureStrips> {
  PictureStripSet? _strips;

  @override
  void initState() {
    super.initState();
    widget.transform.addListener(_look);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _plan();
  }

  @override
  void didUpdateWidget(PictureStrips oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.transform, widget.transform)) {
      oldWidget.transform.removeListener(_look);
      widget.transform.addListener(_look);
    }
    _plan();
  }

  @override
  void dispose() {
    widget.transform.removeListener(_look);
    _strips?.dispose();
    super.dispose();
  }

  void _plan() {
    final pixelWidth = widget.box.width * MediaQuery.devicePixelRatioOf(context);
    final plan = StripPlan.scaled(widget.picture, pixelWidth: pixelWidth);
    if (_strips?.plan != plan) {
      _strips?.dispose();
      final strips = _strips = plan == null ? null : PictureStripSet(plan);
      strips?.arrived.then((shown) {
        if (mounted && identical(_strips, strips)) widget.onSettled?.call(shown);
      });
    }
    _look();
  }

  void _look() => _strips?.show((
    box: widget.box,
    devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    transform: widget.transform.value,
  ));

  @override
  Widget build(BuildContext context) => StripsOver(strips: _strips, under: widget.under);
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
          child: under,
        ),
        if (strips != null) CustomPaint(painter: PictureStripsPainter(strips)),
      ],
    );
  }
}
