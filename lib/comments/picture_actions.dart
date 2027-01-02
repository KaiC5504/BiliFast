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
  /// [save] adds a file to Photos; null, the default off iOS, is a device without it.
  PictureActions({
    this._original = OriginalPicture.file,
    this._share = sharePictureThroughSystem,
    Future<PictureSave> Function(String path)? save,
  }) : _save = save ?? (Platform.isIOS ? PictureHostApi().saveToPhotos : null);

  /// The app's: one for every viewer, so a picture still being saved after its viewer closed isn't saved twice.
  static final PictureActions shared = PictureActions();

  /// A stored file is there sooner than this, and its save shows only how it ended.
  static const noticeAfter = Duration(milliseconds: 200);

  final Future<File> Function(CommentPicture picture) _original;
  final SharePicture _share;
  final Future<PictureSave> Function(String path)? _save;

  final _fetching = <String, Future<File>>{};
  final _saving = <String>{};
  final _sharing = <String>{};

  /// Opens the share sheet over [context], from [from] on an iPad; not once [context]'s page is gone.
  Future<void> share(BuildContext context, CommentPicture picture, {required Rect from}) async {
    // Windows' share window freezes the app.
    if (Platform.isWindows && identical(_share, sharePictureThroughSystem)) {
      Logger.shared.info(LogCategory.ui, 'picture share skipped', {'platform': Platform.operatingSystem});
      return;
    }
    if (!_sharing.add(picture.url)) {
      showToast(context, '正在加载…');
      return;
    }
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
      if (!context.mounted) return;
      await _share(file, mimeType: _mimeType(file.path), origin: _onScreen(from, MediaQuery.sizeOf(context)));
    } catch (error) {
      Logger.shared.warn(LogCategory.ui, 'picture share failed', failureLogFields(error));
      if (context.mounted) showToast(context, '分享失败');
    }
  }

  /// Adds the original to Photos, to the end even if [context]'s page closes meanwhile.
  Future<void> save(BuildContext context, CommentPicture picture) async {
    final save = _save;
    if (save == null) {
      Logger.shared.warn(LogCategory.ui, 'picture save failed', {'error': 'unsupported'});
      showToast(context, '保存失败');
      return;
    }
    if (!_saving.add(picture.url)) {
      showToast(context, '正在保存…');
      return;
    }
    final toasts = _LastingToasts(context);
    final notice = Timer(noticeAfter, () => toasts.show('正在保存…'));
    String message;
    try {
      final file = await _file(picture);
      final result = await save(file.path);
      if (result != PictureSave.saved) {
        Logger.shared.warn(LogCategory.ui, 'picture save failed', {'error': result.name});
      }
      message = switch (result) {
        PictureSave.saved => '已保存到相册',
        PictureSave.refused => '请在系统设置中允许访问相册',
        PictureSave.failed => '保存失败',
      };
    } catch (error) {
      Logger.shared.warn(LogCategory.ui, 'picture save failed', failureLogFields(error));
      message = '保存失败';
    } finally {
      notice.cancel();
      _saving.remove(picture.url);
    }
    toasts
      ..show(message)
      ..close();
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

/// [from] cut to [screen], which may have turned since the tap: iOS refuses an origin that is empty or off the screen.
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
