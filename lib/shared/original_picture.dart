import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bili_core/api.dart' show BiliClient, CommentPicture;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'image_disk_cache.dart';
import 'original_file.dart';
import 'original_strips.dart';
import 'original_strips_view.dart';
import 'remote_image.dart';

export 'original_strips_view.dart' show PictureStrips;

enum OriginalStage { idle, loading, ready }

/// How a viewer shows its picture: one fitted inside [box], or a long one at the box's full width.
typedef _Look = ({Size box, double devicePixelRatio, bool long});

/// One picture's original, fetched when asked and drawn by [OriginalPictureView].
///
/// Once its view has gone it keeps nothing decoded, and a view that comes back draws it again from storage. It is never
/// in Flutter's image cache, where one of its size would push out the lists' covers.
class OriginalPicture extends ChangeNotifier {
  OriginalPicture(this.picture);

  final CommentPicture picture;

  /// Whether Bilibili's CDN serves [picture] scaled, so that its original is a picture of its own.
  static bool offered(CommentPicture picture) => cdnOriginalUrl(picture.url) != null;

  /// The original's file with the extension its bytes call for, downloaded unless it is stored already, sharing a
  /// download under way; [onProgress] hears 0 to 1. It stays for an hour at least. A failure is a
  /// [PictureDownloadException], whose text holds neither the address nor a path.
  static Future<File> file(CommentPicture picture, {ValueChanged<double>? onProgress}) async {
    final url = secureImageUrl(picture.url);
    try {
      final bytes = await _ask(picture, onProgress).bytes;
      return await OriginalFiles.write(url, bytes);
    } catch (error) {
      logOriginalFailure(url, error);
      throw PictureDownloadException(pictureFailure(error));
    }
  }

  static PictureAsk _ask(CommentPicture picture, ValueChanged<double>? onProgress) => ImageDiskCache.current.ask(
    secureImageUrl(picture.url),
    headers: BiliClient.mediaHeaders,
    expectedBytes: (picture.sizeKb * 1024).round(),
    onProgress: onProgress,
  );

  OriginalStage _stage = OriginalStage.idle;
  double _progress = 0;
  bool _disposed = false;

  /// The load under way, and the ask it or a redraw waits for.
  Future<bool>? _loading;
  PictureAsk? _asked;

  DecodedOriginal? _whole;
  PictureStripSet? _strips;

  /// Whether the CDN turned out unable to cut it, so that it is drawn whole however it looks.
  bool _uncut = false;

  /// The view showing it, and what that looks like; the last one's once it has gone.
  Object? _viewer;
  bool _seen = false;
  _Look? _look;
  ValueListenable<Matrix4>? _transform;

  /// Whether a redraw is under way, and which: a view that goes, or comes back, makes the one before it stale.
  int _redraw = 0;
  bool _redrawing = false;

  /// The look it was last decoded for whole or a redraw failed for, which a rebuild that changes nothing doesn't ask
  /// for again. None once the view has gone.
  _Look? _tried;

  OriginalStage get stage => _stage;

  /// 0 to 1 while [OriginalStage.loading]; it starts over when the picture couldn't be cut and is fetched whole.
  double get progress => _progress;

  /// Downloads and decodes it for a viewer of [box]; true once it can be drawn. On a failure it is
  /// [OriginalStage.idle] again. Never throws.
  Future<bool> load({required Size box, required double devicePixelRatio, required bool long}) {
    if (_disposed) return Future.value(false);
    if (_stage == OriginalStage.ready) return Future.value(true);
    return _loading ??= _load((box: box, devicePixelRatio: devicePixelRatio, long: long));
  }

  Future<bool> _load(_Look look) async {
    _stage = OriginalStage.loading;
    _progress = 0;
    _tried = null;
    notifyListeners();
    var drawable = false;
    final plan = _cutFor(look);
    if (plan != null) {
      final strips = _cutInto(plan);
      _showStrips(look);
      drawable = await strips.arrived;
      if (!drawable && identical(_strips, strips)) {
        _uncut = strips.uncuttable;
        _dropStrips();
      }
    }
    if (!drawable && !_disposed && (plan == null || _uncut)) {
      final shown = plan == null ? look : _look ?? look;
      if (_progress > 0) {
        _progress = 0;
        notifyListeners();
      }
      try {
        final whole = await _fetch(shown, _reached);
        drawable = !_disposed;
        if (drawable) {
          _whole = whole;
          _tried = shown;
        } else {
          whole.letGo();
        }
      } catch (error) {
        logOriginalFailure(picture.url, error);
        drawable = false;
      }
    }
    _loading = null;
    if (_disposed) return false;
    _stage = drawable ? OriginalStage.ready : OriginalStage.idle;
    if (drawable) {
      if (_viewer != null) {
        _fit();
      } else if (_seen) {
        _letGo();
      }
    }
    notifyListeners();
    return drawable;
  }

  void _reached(double progress) {
    final before = _progress;
    if (_disposed || _stage != OriginalStage.loading || progress <= before) return;
    _progress = math.min(progress, 1);
    // A 20 MB picture comes in thousands of chunks.
    if ((before * 100).floor() != (_progress * 100).floor()) notifyListeners();
  }

  Future<DecodedOriginal> _fetch(_Look look, ValueChanged<double>? onProgress) async {
    if (scaledFor(picture, look) case final scaled?) {
      try {
        return await _decoded(
          scaled,
          ImageDiskCache.current.ask(scaled, headers: BiliClient.mediaHeaders, onProgress: onProgress),
          look,
          own: (width: picture.width.round(), height: picture.height.round()),
        );
      } catch (error) {
        if (!refusedForGood(error)) rethrow;
        logOriginalFailure(scaled, error);
      }
    }
    return _decoded(secureImageUrl(picture.url), _ask(picture, onProgress), look);
  }

  Future<DecodedOriginal> _decoded(
    String address,
    PictureAsk asked,
    _Look look, {
    ({int width, int height})? own,
  }) async {
    _asked = asked;
    final Uint8List bytes;
    try {
      bytes = await asked.bytes;
    } finally {
      if (identical(_asked, asked)) _asked = null;
    }
    try {
      return await DecodedOriginal.decode(
        bytes,
        (width, height) =>
            originalDecodeSize(width, height, box: look.box, devicePixelRatio: look.devicePixelRatio, long: look.long),
        own: own,
      );
    } catch (_) {
      unawaited(ImageDiskCache.current.forget(address));
      rethrow;
    }
  }

  /// The address of [picture] scaled by the CDN to the size it is decoded at for [look]; null where the original itself
  /// is asked. Only a JPEG is decoded straight to a smaller size: anything else the engine decodes whole first, which
  /// for 81 million pixels takes 400 MB on top of the result. A GIF would stand still.
  @visibleForTesting
  static String? scaledFor(CommentPicture picture, ({Size box, double devicePixelRatio, bool long}) look) {
    final url = cdnOriginalUrl(picture.url);
    final width = picture.width.round();
    final height = picture.height.round();
    if (url == null || width <= 0 || height <= 0 || width * height <= _largestWhole) return null;
    if (RegExp(r'\.(jpe?g|gif)$', caseSensitive: false).hasMatch(url)) return null;
    // A PNG stays one: it loses nothing, and is smaller than the original as it has fewer pixels. Any other kind would
    // grow many times over as a PNG.
    final png = url.toLowerCase().endsWith('.png');
    final kind = png ? '.png' : '_100q.webp';
    final scale = math.min(
      _decodeScale(width, height, look.box, look.devicePixelRatio, long: look.long),
      png ? 1.0 : longestWebp / math.max(width, height),
    );
    int side(int own) => math.max((own * scale).floor(), 1);
    return '$url@${side(width)}w_${side(height)}h$kind';
  }

  static const _largestWhole = 40 * 1000 * 1000;

  /// How [picture] is cut when, drawn for [look], it is too tall to be one texture or takes more than the budget; null
  /// when it is drawn whole. A GIF is never cut, as its strips would stand still.
  @visibleForTesting
  static StripPlan? stripsFor(CommentPicture picture, ({Size box, double devicePixelRatio, bool long}) look) {
    if (!look.long || picture.url.toLowerCase().endsWith('.gif')) return null;
    final plan = StripPlan.original(picture);
    if (plan == null) return null;
    final width = math.min(plan.width, sharpestWidth(look.box.width, look.devicePixelRatio));
    final height = width * plan.height / plan.width;
    return height > _tallestWhole || width * height * 4 > pictureBudget ? plan : null;
  }

  static const _tallestWhole = 8192;

  StripPlan? _cutFor(_Look look) => _uncut ? null : stripsFor(picture, look);

  PictureStripSet _cutInto(StripPlan plan) {
    _dropStrips();
    late final PictureStripSet strips;
    return _strips = strips = PictureStripSet(plan, onProgress: () => _reached(strips.progress));
  }

  void _dropStrips() {
    _strips?.dispose();
    _strips = null;
  }

  void _showStrips(_Look look) => _strips?.show((
    box: look.box,
    devicePixelRatio: look.devicePixelRatio,
    transform: _transform?.value ?? Matrix4.identity(),
  ));

  /// [viewer] shows it as [look] from now on, or what it looks like changed.
  void _attach(Object viewer, _Look look, ValueListenable<Matrix4> transform) {
    _viewer = viewer;
    _seen = true;
    _look = look;
    _transform = transform;
    if (_stage == OriginalStage.ready) {
      _fit();
    } else {
      _showStrips(look);
    }
  }

  void _detach(Object viewer) {
    if (_disposed || !identical(_viewer, viewer)) return;
    _viewer = null;
    _transform = null;
    if (_stage == OriginalStage.ready) _letGo();
  }

  /// The zoom or the scroll moved.
  void _moved(Object viewer) {
    if (_look case final look? when identical(_viewer, viewer)) _showStrips(look);
  }

  void _endRedraw() {
    _redraw += 1;
    _redrawing = false;
    _asked?.cancel();
    _asked = null;
  }

  void _letGo() {
    _endRedraw();
    _tried = null;
    _whole?.letGo();
    _whole = null;
    _dropStrips();
  }

  /// Makes what is decoded right for the view there is: what a view that went let go, or a turned screen asks for.
  void _fit() {
    final look = _look!;
    if (_tried != look) _tried = null;
    final plan = _cutFor(look);
    if (plan != null) {
      if (_redrawing) _endRedraw();
      if (_strips?.plan != plan) {
        if (_tried == look) return;
        final strips = _cutInto(plan);
        unawaited(strips.arrived.then((drawable) => _stripsRedrawn(strips, drawable)));
      }
      _showStrips(look);
    } else if (_tried == look || (_whole?.fits(look.box, look.devicePixelRatio, long: look.long) ?? false)) {
      // Strips still coming for the look before would take its place.
      if (_whole != null) _dropStrips();
    } else if (!_redrawing) {
      _redrawing = true;
      unawaited(_redrawWhole(look, ++_redraw));
    }
  }

  void _stripsRedrawn(PictureStripSet strips, bool drawable) {
    if (_disposed || !identical(_strips, strips)) return;
    if (drawable) {
      _whole?.letGo();
      _whole = null;
      _tried = null;
    } else {
      _uncut = strips.uncuttable;
      _dropStrips();
      if (_uncut || _redrawing) {
        _fit();
      } else {
        _tried = _look;
        if (_whole == null) _stage = OriginalStage.idle;
      }
    }
    notifyListeners();
  }

  Future<void> _redrawWhole(_Look look, int redraw) async {
    DecodedOriginal? whole;
    try {
      whole = await _fetch(look, null);
    } catch (error) {
      if (!_disposed && redraw == _redraw) logOriginalFailure(picture.url, error);
    }
    if (_disposed || redraw != _redraw) {
      whole?.letGo();
      return;
    }
    _redrawing = false;
    _tried = look;
    if (whole != null) {
      _whole?.letGo();
      _whole = whole;
      _dropStrips();
    } else if (_whole == null && _strips == null) {
      _stage = OriginalStage.idle;
    }
    if (_look != look && _stage == OriginalStage.ready) _fit();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _letGo();
    super.dispose();
  }
}

/// The size a [width] × [height] picture decodes at for a viewer of [box]: no larger than its largest zoom shows, than
/// the picture or than the budget, and within the side the engine would shrink it to by itself.
@visibleForTesting
ui.TargetImageSize originalDecodeSize(
  int width,
  int height, {
  required Size box,
  required double devicePixelRatio,
  required bool long,
}) {
  final scale = _decodeScale(width, height, box, devicePixelRatio, long: long);
  if (scale >= 1) return const ui.TargetImageSize();
  // Only one side is given, so the engine keeps the shape.
  return width >= height
      ? ui.TargetImageSize(width: math.max((width * scale).floor(), 1))
      : ui.TargetImageSize(height: math.max((height * scale).floor(), 1));
}

/// The longest side Impeller makes a texture of.
const _longestSide = 16384;

double _decodeScale(int width, int height, Size box, double devicePixelRatio, {required bool long}) {
  if (width <= 0 || height <= 0) return 1;
  final across = sharpestWidth(box.width, devicePixelRatio) / width;
  final zoomed = long ? across : math.min(across, sharpestWidth(box.height, devicePixelRatio) / height);
  final budget = math.sqrt(pictureBudget / (width * height * 4));
  return [1.0, zoomed, budget, _longestSide / math.max(width, height)].reduce(math.min);
}

/// A decoded original, held outside Flutter's image cache: a still one's frame, or a moving one's codec, which gives
/// frames only while a view listens.
final class DecodedOriginal {
  DecodedOriginal._(this._completer, this._handle, this._own, this._scale);

  final ImageStreamCompleter _completer;
  final ImageStreamCompleterHandle _handle;

  /// The picture's own size, and how much of it was decoded.
  final ({int width, int height}) _own;
  final double _scale;

  ImageProvider get image => _HeldImage(_completer);

  /// [bytes] with the first frame ready, at the size [target] gives for theirs. [own] is the original's size when they
  /// are a smaller copy of it.
  static Future<DecodedOriginal> decode(
    Uint8List bytes,
    ui.TargetImageSize Function(int width, int height) target, {
    ({int width, int height})? own,
  }) async {
    var size = own ?? (width: 0, height: 0);
    final codec = await PaintingBinding.instance.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) {
        size = own ?? (width: width, height: height);
        return target(width, height);
      },
    );
    final completer = MultiFrameImageStreamCompleter(codec: Future.value(codec), scale: 1);
    final handle = completer.keepAlive();
    final first = Completer<double>();
    final listener = ImageStreamListener(
      (image, _) {
        // The longer side says it best: the shorter one's rounding can be a good part of it.
        final scale = math.max(image.image.width, image.image.height) / math.max(size.width, size.height);
        image.dispose();
        if (!first.isCompleted) first.complete(scale);
      },
      onError: (error, stack) {
        if (!first.isCompleted) first.completeError(error, stack);
      },
    );
    completer.addListener(listener);
    try {
      final scale = await first.future;
      // A GIF cut short stops at its last good frame.
      completer.addEphemeralErrorListener((_, _) {});
      return DecodedOriginal._(completer, handle, size, scale);
    } catch (_) {
      handle.dispose();
      rethrow;
    } finally {
      completer.removeListener(listener);
    }
  }

  /// Whether a viewer of [box] would decode it no larger.
  bool fits(Size box, double devicePixelRatio, {required bool long}) =>
      _scale >= _decodeScale(_own.width, _own.height, box, devicePixelRatio, long: long) * 0.99;

  void letGo() => _handle.dispose();
}

/// An image whose stream is already there, so it is never put in Flutter's image cache.
@immutable
final class _HeldImage extends ImageProvider<_HeldImage> {
  const _HeldImage(this._completer);

  final ImageStreamCompleter _completer;

  @override
  Future<_HeldImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  void resolveStreamForKey(
    ImageConfiguration configuration,
    ImageStream stream,
    _HeldImage key,
    ImageErrorListener handleError,
  ) {
    if (stream.completer == null) stream.setCompleter(_completer);
  }

  @override
  bool operator ==(Object other) => other is _HeldImage && identical(other._completer, _completer);

  @override
  int get hashCode => identityHashCode(_completer);
}

/// [original] over the whole of its picture's room (fitted inside the viewer, or a [long] one's full width and height),
/// with [under] until it is drawn there and wherever it is not.
class OriginalPictureView extends StatefulWidget {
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
  State<OriginalPictureView> createState() => _OriginalPictureViewState();
}

class _OriginalPictureViewState extends State<OriginalPictureView> {
  @override
  void initState() {
    super.initState();
    widget.original.addListener(_changed);
    widget.transform.addListener(_moved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attach();
  }

  @override
  void didUpdateWidget(OriginalPictureView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.original, widget.original)) {
      oldWidget.original
        ..removeListener(_changed)
        .._detach(this);
      widget.original.addListener(_changed);
    }
    if (!identical(oldWidget.transform, widget.transform)) {
      oldWidget.transform.removeListener(_moved);
      widget.transform.addListener(_moved);
    }
    _attach();
  }

  @override
  void dispose() {
    widget.transform.removeListener(_moved);
    widget.original
      ..removeListener(_changed)
      .._detach(this);
    super.dispose();
  }

  void _attach() => widget.original._attach(this, (
    box: widget.box,
    devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    long: widget.long,
  ), widget.transform);

  void _changed() => setState(() {});

  void _moved() => widget.original._moved(this);

  @override
  Widget build(BuildContext context) {
    final whole = widget.original._whole;
    // Turned so that the picture fits inside, its box is no longer the strips' shape.
    final strips = widget.long ? widget.original._strips : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (whole == null)
          StripsOver(key: const ValueKey('original-under'), strips: strips, under: widget.under)
        else
          Image(
            key: const ValueKey('original-whole'),
            image: whole.image,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            excludeFromSemantics: true,
          ),
      ],
    );
  }
}
