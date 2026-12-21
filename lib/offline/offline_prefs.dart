import 'dart:convert';
import 'dart:io';

import 'package:bili_core/devlog.dart';
import 'package:flutter/foundation.dart';

/// A 离线缓存 line's order: [forward] is a 收藏夹's newest favourite first (最新在前, the official favourites' 正序) and a
/// 合集's or a multi-part video's episode order (正序); [reverse] turns either round (最早在前, 倒序).
enum LineOrder { forward, reverse }

/// 离线缓存设置, kept on the phone as a small JSON file in the support folder (`offline_prefs.json`), with each line's
/// own order and each 收藏夹's 自动缓存.
class OfflinePrefs extends ChangeNotifier {
  OfflinePrefs._(
    this._path,
    this._autoCacheFavourites,
    this._autoCacheWifiOnly,
    this._folderOrder,
    this._lineOrders,
    this._autoCacheOff,
    this._autoCacheOnSince,
    this._logger,
    this._now,
  );

  /// Kept in memory only, for tests and for platforms without a support folder.
  factory OfflinePrefs.memory({
    bool autoCacheFavourites = false,
    bool autoCacheWifiOnly = true,
    LineOrder folderOrder = LineOrder.forward,
    Logger? logger,
    DateTime Function()? now,
  }) => OfflinePrefs._(
    null,
    autoCacheFavourites,
    autoCacheWifiOnly,
    folderOrder,
    {},
    {},
    {},
    logger ?? Logger.shared,
    now ?? DateTime.now,
  );

  /// [path] null keeps it in memory. A file that can't be read is set aside as `.bad` and the defaults apply; a value
  /// of the wrong type falls back to its default, logged by its key.
  static Future<OfflinePrefs> load(String? path, {Logger? logger, DateTime Function()? now}) async {
    final log = logger ?? Logger.shared;
    final clock = now ?? DateTime.now;
    OfflinePrefs defaults() => OfflinePrefs._(path, false, true, LineOrder.forward, {}, {}, {}, log, clock);
    if (path == null) return defaults();
    final file = File(path);
    if (!await file.exists()) return defaults();
    try {
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, Object?>) throw const FormatException('not an object');
      void ignored(String key) => log.warn(LogCategory.app, 'offline prefs value ignored', {'key': key});
      bool read(String key, bool fallback) {
        final value = json[key];
        if (value is bool) return value;
        if (value != null) ignored(key);
        return fallback;
      }

      final folderOrder = _order(json['folderOrder']);
      if (folderOrder == null && json['folderOrder'] != null) ignored('folderOrder');
      final lineOrders = <String, LineOrder>{};
      if (json['lineOrders'] case final Map<String, Object?> orders) {
        for (final MapEntry(:key, :value) in orders.entries) {
          if (_order(value) case final order?) lineOrders[key] = order;
        }
      } else if (json['lineOrders'] != null) {
        ignored('lineOrders');
      }
      final off = <int>{};
      if (json['autoCacheOffFolders'] case final List<Object?> ids) {
        off.addAll(ids.whereType<int>());
      } else if (json['autoCacheOffFolders'] != null) {
        ignored('autoCacheOffFolders');
      }
      final onSince = <int, DateTime>{};
      if (json['autoCacheOnSince'] case final Map<String, Object?> since) {
        for (final MapEntry(:key, :value) in since.entries) {
          final id = int.tryParse(key);
          if (id != null && value is int) onSince[id] = DateTime.fromMillisecondsSinceEpoch(value);
        }
      } else if (json['autoCacheOnSince'] != null) {
        ignored('autoCacheOnSince');
      }
      return OfflinePrefs._(
        path,
        read('autoCacheFavourites', false),
        read('autoCacheWifiOnly', true),
        folderOrder ?? LineOrder.forward,
        lineOrders,
        off,
        onSince,
        log,
        clock,
      );
    } catch (error) {
      log.warn(LogCategory.app, 'offline prefs unreadable, using defaults', {'error': _reason(error)});
    }
    try {
      await file.rename('$path.bad');
    } catch (error) {
      log.warn(LogCategory.app, 'offline prefs not set aside', {'error': _reason(error)});
    }
    return defaults();
  }

  static LineOrder? _order(Object? value) => LineOrder.values.where((order) => order.name == value).firstOrNull;

  final String? _path;
  final Logger _logger;
  final DateTime Function() _now;
  bool _autoCacheFavourites;
  bool _autoCacheWifiOnly;
  LineOrder _folderOrder;
  final Map<String, LineOrder> _lineOrders;
  final Set<int> _autoCacheOff;
  final Map<int, DateTime> _autoCacheOnSince;
  Future<void> _writing = Future.value();

  /// 收藏后自动缓存: a video favourited from now on is cached into 离线缓存, grouped by its folder.
  bool get autoCacheFavourites => _autoCacheFavourites;

  /// 仅Wi-Fi下自动缓存: favourites found on mobile data wait for Wi-Fi.
  bool get autoCacheWifiOnly => _autoCacheWifiOnly;

  /// 收藏夹默认排序: the order of every 收藏夹 line that has none of its own. 合集 and multi-part videos start
  /// [LineOrder.forward] whatever it says.
  LineOrder get folderOrder => _folderOrder;

  /// The order line [key] (`ShelfGroup.key`) was given on its page or its 选集; null when never set.
  LineOrder? lineOrder(String key) => _lineOrders[key];

  /// The 收藏夹 [folder]'s 自动缓存 (its ⋮): on unless turned off.
  bool autoCachesFolder(int folder) => !_autoCacheOff.contains(folder);

  /// When [folder]'s 自动缓存 was last turned back on: what was favourited into it before then isn't cached. Null for
  /// a folder never turned off.
  DateTime? autoCacheOnSince(int folder) => _autoCacheOnSince[folder];

  /// Sets 收藏后自动缓存 and saves it. When the write fails (logged) the old value, the one the next launch reads,
  /// comes back, notified, and it throws.
  Future<void> setAutoCacheFavourites(bool value) {
    if (value == _autoCacheFavourites) return Future.value();
    _autoCacheFavourites = value;
    return _changed(() {
      if (_autoCacheFavourites != value) return false;
      _autoCacheFavourites = !value;
      return true;
    });
  }

  /// Sets 仅Wi-Fi下自动缓存 and saves it, as [setAutoCacheFavourites].
  Future<void> setAutoCacheWifiOnly(bool value) {
    if (value == _autoCacheWifiOnly) return Future.value();
    _autoCacheWifiOnly = value;
    return _changed(() {
      if (_autoCacheWifiOnly != value) return false;
      _autoCacheWifiOnly = !value;
      return true;
    });
  }

  /// Sets 收藏夹默认排序 and saves it, as [setAutoCacheFavourites].
  Future<void> setFolderOrder(LineOrder value) {
    final old = _folderOrder;
    if (value == old) return Future.value();
    _folderOrder = value;
    return _changed(() {
      if (_folderOrder != value) return false;
      _folderOrder = old;
      return true;
    });
  }

  /// Sets line [key]'s own order and saves it, as [setAutoCacheFavourites].
  Future<void> setLineOrder(String key, LineOrder value) {
    final old = _lineOrders[key];
    if (value == old) return Future.value();
    _lineOrders[key] = value;
    return _changed(() {
      if (_lineOrders[key] != value) return false;
      if (old == null) {
        _lineOrders.remove(key);
      } else {
        _lineOrders[key] = old;
      }
      return true;
    });
  }

  /// Turns [folder]'s 自动缓存 on or off and saves it, as [setAutoCacheFavourites]; turned on, it notes the time
  /// ([autoCacheOnSince]).
  Future<void> setAutoCacheFolder(int folder, bool on) {
    if (on == autoCachesFolder(folder)) return Future.value();
    final since = _autoCacheOnSince[folder];
    if (on) {
      _autoCacheOff.remove(folder);
      _autoCacheOnSince[folder] = _now();
    } else {
      _autoCacheOff.add(folder);
    }
    return _changed(() {
      if (autoCachesFolder(folder) != on) return false;
      if (on) {
        _autoCacheOff.add(folder);
        if (since == null) {
          _autoCacheOnSince.remove(folder);
        } else {
          _autoCacheOnSince[folder] = since;
        }
      } else {
        _autoCacheOff.remove(folder);
      }
      return true;
    });
  }

  /// [undo] puts the old value back after a failed write, unless a later change already replaced it.
  Future<void> _changed(bool Function() undo) {
    notifyListeners();
    final path = _path;
    if (path == null) return Future.value();
    // One write after another, each of the values as it starts, so an older state never lands last and a value put
    // back isn't written by the next; a failed one doesn't stop the next.
    final write = _writing.then((_) => _write(path, undo));
    _writing = write.then((_) {}, onError: (Object _) {});
    return write;
  }

  Map<String, Object?> _json() => {
    'autoCacheFavourites': _autoCacheFavourites,
    'autoCacheWifiOnly': _autoCacheWifiOnly,
    'folderOrder': _folderOrder.name,
    if (_lineOrders.isNotEmpty)
      'lineOrders': {for (final MapEntry(:key, :value) in _lineOrders.entries) key: value.name},
    if (_autoCacheOff.isNotEmpty) 'autoCacheOffFolders': _autoCacheOff.toList(),
    if (_autoCacheOnSince.isNotEmpty)
      'autoCacheOnSince': {
        for (final MapEntry(:key, :value) in _autoCacheOnSince.entries) '$key': value.millisecondsSinceEpoch,
      },
  };

  Future<void> _write(String path, bool Function() undo) async {
    try {
      await File(path).parent.create(recursive: true);
      final temporary = File('$path.tmp');
      await temporary.writeAsString(jsonEncode(_json()), flush: true);
      await temporary.rename(path);
    } catch (error) {
      _logger.warn(LogCategory.app, 'offline prefs not saved', {'error': _reason(error)});
      if (undo()) notifyListeners();
      rethrow;
    }
  }

  /// The error without the text that failed (a FormatException's toString quotes it) or a path.
  static String _reason(Object error) => switch (error) {
    FormatException(:final message) => message,
    FileSystemException(:final osError?) => 'os error ${osError.errorCode}',
    _ => '${error.runtimeType}',
  };

  /// Waits for the writes made so far; for tests.
  Future<void> settle() => _writing;
}
