import 'dart:async';
import 'dart:io';

import 'package:bili_core/api.dart' show CommentPicture;
import 'package:bili_core/devlog.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import '../shared/ios/picture_api.g.dart';
import '../shared/original_picture.dart';
import '../shared/request_failure.dart';
import '../shared/toast.dart';

/// Hands a picture's file to the share sheet, which on an iPad points at [origin].
typedef SharePicture = Future<void> Function(File file, {String? mimeType, required Rect origin});

Future<void> sharePictureThroughSystem(File file, {String? mimeType, required Rect origin}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType)],
      sharePositionOrigin: origin,
    ),
  );
}

/// What the picture viewer's ⋮ sheet does with a picture's original file: 分享 and 保存图片. Each says how it went in a
/// toast and never throws.
class PictureActions {
  /// [mayAdd] asks for Photos and [save] adds a file to it; null, the default off iOS, is a device without it.
  PictureActions({
    this._original = OriginalPicture.file,
    this._share = sharePictureThroughSystem,
    Future<bool> Function()? mayAdd,
    Future<PictureSaved> Function(String path)? save,
  }) : _mayAdd = mayAdd ?? (Platform.isIOS ? PictureHostApi().mayAddToPhotos : null),
       _save = save ?? (Platform.isIOS ? PictureHostApi().saveToPhotos : null);

  /// The app's: one for every viewer, so a picture still being saved after its viewer closed isn't saved twice.
  static final PictureActions shared = PictureActions();

  /// A stored file is there sooner than this, and its save shows only how it ended.
  static const noticeAfter = Duration(milliseconds: 200);

  final Future<File> Function(CommentPicture picture) _original;
  final SharePicture _share;
  final Future<bool> Function()? _mayAdd;
  final Future<PictureSaved> Function(String path)? _save;

  final _fetching = <String, Future<File>>{};

  /// The saves under way by address: false while iOS's question may be up.
  final _saving = <String, bool>{};

  /// Who waits for each address, the newest last.
  final _sharing = <String, List<_ShareRequest>>{};

  /// The address last asked to be shared.
  String? _lastShared;

  /// Opens the share sheet over [context], from [from] on an iPad; not once [context]'s page is gone. Asked again while
  /// the file is still coming, it opens once, for the newest request whose page is there, and not at all once another picture is shared.
  Future<void> share(BuildContext context, CommentPicture picture, {required Rect from}) async {
    // Windows' share window freezes the app.
    if (Platform.isWindows && identical(_share, sharePictureThroughSystem)) {
      Logger.shared.info(LogCategory.ui, 'picture share skipped', {'platform': Platform.operatingSystem});
      return;
    }
    final request = (context: context, from: from);
    _lastShared = picture.url;
    if (_sharing[picture.url] case final waiting?) {
      waiting.add(request);
      showToast(context, '正在加载…');
      return;
    }
    final requests = _sharing[picture.url] = [request];
    final notice = Timer(noticeAfter, () {
      if (context.mounted) showToast(context, '正在加载…');
    });
    try {
      final File file;
      try {
        file = await _file(picture);
      } finally {
        notice.cancel();
        _sharing.remove(picture.url);
      }
      if (_lastShared != picture.url) return;
      for (final (:context, :from) in requests.reversed) {
        if (!context.mounted) continue;
        await _share(file, mimeType: _mimeType(file.path), origin: _onScreen(from, MediaQuery.sizeOf(context)));
        break;
      }
    } catch (error) {
      Logger.shared.warn(LogCategory.ui, 'picture share failed', failureLogFields(error));
      if (_lastShared != picture.url) return;
      for (final (:context, from: _) in requests.reversed) {
        if (!context.mounted) continue;
        showToast(context, '分享失败');
        break;
      }
    }
  }

  /// Adds the original to Photos, to the end even if [context]'s page closes meanwhile. Downloads nothing unless the
  /// user lets it in.
  Future<void> save(BuildContext context, CommentPicture picture) async {
    final (mayAdd, save) = (_mayAdd, _save);
    if (mayAdd == null || save == null) {
      Logger.shared.warn(LogCategory.ui, 'picture save failed', {'error': 'unsupported'});
      showToast(context, '保存失败');
      return;
    }
    if (_saving[picture.url] case final begun?) {
      if (begun) showToast(context, '正在保存…');
      return;
    }
    _saving[picture.url] = false;
    final toasts = _LastingToasts(context);
    Timer? notice;
    String message;
    try {
      if (await mayAdd()) {
        _saving[picture.url] = true;
        notice = Timer(noticeAfter, () => toasts.show('正在保存…'));
        final file = await _file(picture);
        final result = await save(file.path);
        _logSave(result);
        message = result.saved ? '已保存到相册' : '保存失败';
      } else {
        Logger.shared.warn(LogCategory.ui, 'picture save failed', {'error': 'refused'});
        message = '请在系统设置中允许访问相册';
      }
    } catch (error) {
      Logger.shared.warn(LogCategory.ui, 'picture save failed', failureLogFields(error));
      message = '保存失败';
    } finally {
      notice?.cancel();
      _saving.remove(picture.url);
    }
    toasts
      ..show(message)
      ..close();
  }

  /// Nothing for a file Photos took as it is.
  static void _logSave(PictureSaved result) {
    if (result.saved && !result.converted) return;
    Logger.shared.warn(LogCategory.ui, result.saved ? 'picture saved converted' : 'picture save failed', {
      'converted': result.converted,
      'errors': result.errors.join(', '),
    });
  }

  Future<File> _file(CommentPicture picture) => _fetching[picture.url] ??= _fetch(picture);

  Future<File> _fetch(CommentPicture picture) async {
    // Past this the map holds the call, so a fetch that fails at once still takes its entry out.
    await null;
    try {
      return await _original(picture);
    } finally {
      unawaited(_fetching.remove(picture.url));
    }
  }
}

typedef _ShareRequest = ({BuildContext context, Rect from});

/// Toasts that outlive the viewer they began in: an empty entry in the root overlay keeps the place a toast needs,
/// until [close].
class _LastingToasts {
  _LastingToasts(this._viewer) : _overlay = Overlay.maybeOf(_viewer, rootOverlay: true) {
    _overlay?.insert(_entry);
  }

  final BuildContext _viewer;
  final OverlayState? _overlay;
  final _place = GlobalKey();
  late final _entry = OverlayEntry(builder: (_) => SizedBox.shrink(key: _place));

  void show(String message) {
    // The entry is built a frame after its insertion; a save over before then still has the viewer.
    final place = _viewer.mounted ? _viewer : _place.currentContext;
    if (place != null) showToast(place, message);
  }

  void close() {
    if (_overlay != null) _entry.remove();
    _entry.dispose();
  }
}

/// [from] cut to [screen], which may have turned since the tap: an iPad's share sheet would point at a place out of
/// sight.
Rect _onScreen(Rect from, Size screen) {
  final cut = from.intersect(Offset.zero & screen);
  if (!cut.isEmpty) return cut;
  return Rect.fromCenter(center: screen.bottomCenter(const Offset(0, -1)), width: 2, height: 2);
}

/// Null leaves it to the share sheet, which guesses from the path.
String? _mimeType(String path) => switch (path.split('.').last.toLowerCase()) {
  'jpg' || 'jpeg' => 'image/jpeg',
  'png' => 'image/png',
  'gif' => 'image/gif',
  'webp' => 'image/webp',
  'avif' => 'image/avif',
  'heic' => 'image/heic',
  'bmp' => 'image/bmp',
  _ => null,
};
