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
  OfflinePrefs._(this._path, _Values values, this._logger, this._now) : _values = values, _saved = values.copy();

  /// Kept in memory only, for tests and for platforms without a support folder.
  factory OfflinePrefs.memory({
    bool autoCacheFavourites = false,
    bool autoCacheWifiOnly = true,
    LineOrder folderOrder = LineOrder.forward,
    Logger? logger,
    DateTime Function()? now,
  }) => OfflinePrefs._(
    null,
    _Values(autoCacheFavourites: autoCacheFavourites, autoCacheWifiOnly: autoCacheWifiOnly, folderOrder: folderOrder),
    logger ?? Logger.shared,
    now ?? DateTime.now,
  );

  /// [path] null keeps it in memory. A file that can't be read is set aside as `.bad` and the defaults apply. A value
  /// of the wrong type falls back to its default, and a wrong entry in a map is left out, each logged once by its key.
  static Future<OfflinePrefs> load(String? path, {Logger? logger, DateTime Function()? now}) async {
    final log = logger ?? Logger.shared;
    OfflinePrefs prefs([_Values? values]) => OfflinePrefs._(path, values ?? _Values(), log, now ?? DateTime.now);
    if (path == null) return prefs();
    final file = File(path);
    if (!await file.exists()) return prefs();
    try {
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, Object?>) throw const FormatException('not an object');
      return prefs(
        _Values.fromJson(json, (key) => log.warn(LogCategory.app, 'offline prefs value ignored', {'key': key})),
      );
    } catch (error) {
      log.warn(LogCategory.app, 'offline prefs unreadable, using defaults', {'error': _reason(error)});
    }
    try {
      await file.rename('$path.bad');
    } catch (error) {
      log.warn(LogCategory.app, 'offline prefs not set aside', {'error': _reason(error)});
    }
    return prefs();
  }

  final String? _path;
  final Logger _logger;
  final DateTime Function() _now;
  final _Values _values;

  /// What the file holds: the values last written, or loaded.
  _Values _saved;
  Future<void> _writing = Future.value();

  /// 收藏后自动缓存: a video favourited from now on into a 收藏夹 whose 自动缓存 is on ([autoCachesFolder]) is cached
  /// into 离线缓存, grouped by its folder.
  bool get autoCacheFavourites => _values.autoCacheFavourites;

  /// 仅Wi-Fi下自动缓存: favourites found on mobile data wait for Wi-Fi.
  bool get autoCacheWifiOnly => _values.autoCacheWifiOnly;

  /// 收藏夹默认排序: the order of every 收藏夹 line that has none of its own. 合集 and multi-part videos start
  /// [LineOrder.forward] whatever it says.
  LineOrder get folderOrder => _values.folderOrder;

  /// The order line [key] (`ShelfGroup.key`) was given on its page or its 选集; null when never set.
  LineOrder? lineOrder(String key) => _values.lineOrders[key];

  /// The 收藏夹 [folder]'s 自动缓存 (its ⋮): on unless turned off.
  bool autoCachesFolder(int folder) =>
      !_values.autoCacheFolders.containsKey(folder) || _values.autoCacheFolders[folder] != null;

  /// When [folder]'s 自动缓存 was last turned back on: what was favourited into it before then isn't cached. Null for
  /// a folder never turned off, and for one that is off.
  DateTime? autoCacheOnSince(int folder) => _values.autoCacheFolders[folder];

  /// Sets 收藏后自动缓存 and saves it. A refused save is logged and throws, and the value, unless changed since, goes
  /// back to the one the file holds (what the next launch reads), notified.
  Future<void> setAutoCacheFavourites(bool value) =>
      _set(value, (values) => values.autoCacheFavourites, (values, on) => values.autoCacheFavourites = on);

  /// Sets 仅Wi-Fi下自动缓存 and saves it, as [setAutoCacheFavourites].
  Future<void> setAutoCacheWifiOnly(bool value) =>
      _set(value, (values) => values.autoCacheWifiOnly, (values, on) => values.autoCacheWifiOnly = on);

  /// Sets 收藏夹默认排序 and saves it, as [setAutoCacheFavourites].
  Future<void> setFolderOrder(LineOrder value) =>
      _set(value, (values) => values.folderOrder, (values, order) => values.folderOrder = order);

  /// Sets line [key]'s own order and saves it, as [setAutoCacheFavourites].
  Future<void> setLineOrder(String key, LineOrder value) => _setEntry((values) => values.lineOrders, key, value);

  /// Turns [folder]'s 自动缓存 on or off and saves it, as [setAutoCacheFavourites]; turned on, it notes the time
  /// ([autoCacheOnSince]).
  Future<void> setAutoCacheFolder(int folder, bool on) {
    if (on == autoCachesFolder(folder)) return Future.value();
    return _setEntry((values) => values.autoCacheFolders, folder, on ? _now() : null);
  }

  /// Sets what [read] and [write] reach to [value], notifies and saves. After a refused save, a value still [value]
  /// goes back to what the file holds: the value before this change may be another refused one, never written.
  Future<void> _set<T>(T value, T Function(_Values values) read, void Function(_Values values, T value) write) {
    if (read(_values) == value) return Future.value();
    write(_values, value);
    notifyListeners();
    final path = _path;
    if (path == null) return Future.value();
    // One write after another, each of the values as it starts, so an older state never lands last and what a refused
    // one puts back is what the next writes; a refused one doesn't stop the next.
    final saving = _writing.then((_) async {
      try {
        await _write(path);
      } catch (error) {
        _logger.warn(LogCategory.app, 'offline prefs not saved', {'error': _reason(error)});
        final held = read(_saved);
        if (read(_values) == value && held != value) {
          write(_values, held);
          notifyListeners();
        }
        rethrow;
      }
    });
    _writing = saving.then((_) {}, onError: (Object _) {});
    return saving;
  }

  /// [_set] for [key]'s entry in the map [map] reaches, where an entry holding null isn't the same as none.
  Future<void> _setEntry<K, V>(Map<K, V> Function(_Values values) map, K key, V value) => _set<({V value})?>(
    (value: value),
    (values) => map(values).containsKey(key) ? (value: map(values)[key] as V) : null,
    (values, entry) => entry == null ? map(values).remove(key) : map(values)[key] = entry.value,
  );

  Future<void> _write(String path) async {
    final values = _values.copy();
    await File(path).parent.create(recursive: true);
    final temporary = File('$path.tmp');
    await temporary.writeAsString(jsonEncode(values.toJson()), flush: true);
    await temporary.rename(path);
    _saved = values;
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

/// Everything [OfflinePrefs] keeps, so what shows and what the file holds are each one value.
final class _Values {
  _Values({
    this.autoCacheFavourites = false,
    this.autoCacheWifiOnly = true,
    this.folderOrder = LineOrder.forward,
    Map<String, LineOrder>? lineOrders,
    Map<int, DateTime?>? autoCacheFolders,
  }) : lineOrders = lineOrders ?? {},
       autoCacheFolders = autoCacheFolders ?? {};

  /// [ignored] hears the key of each value of the wrong type, and of each map an entry was left out of.
  factory _Values.fromJson(Map<String, Object?> json, void Function(String key) ignored) {
    bool flag(String key, bool fallback) {
      final value = json[key];
      if (value is bool) return value;
      if (value != null) ignored(key);
      return fallback;
    }

    Map<K, V> map<K, V>(String key, (K, V)? Function(String name, Object? value) read) {
      final kept = <K, V>{};
      switch (json[key]) {
        case null:
          break;
        case final Map<String, Object?> entries:
          for (final MapEntry(key: name, :value) in entries.entries) {
            if (read(name, value) case (final k, final v)) kept[k] = v;
          }
          if (kept.length < entries.length) ignored(key);
        default:
          ignored(key);
      }
      return kept;
    }

    final folderOrder = _order(json['folderOrder']);
    if (folderOrder == null && json['folderOrder'] != null) ignored('folderOrder');
    return _Values(
      autoCacheFavourites: flag('autoCacheFavourites', false),
      autoCacheWifiOnly: flag('autoCacheWifiOnly', true),
      folderOrder: folderOrder ?? LineOrder.forward,
      lineOrders: map('lineOrders', _lineEntry),
      autoCacheFolders: map('autoCacheFolders', _folderEntry),
    );
  }

  bool autoCacheFavourites;
  bool autoCacheWifiOnly;
  LineOrder folderOrder;
  final Map<String, LineOrder> lineOrders;

  /// Each 收藏夹's 自动缓存 by its id: none is on and never turned off, null is off, a time is on since then.
  final Map<int, DateTime?> autoCacheFolders;

  /// [DateTime]'s range either side of the epoch, in milliseconds; past it the constructor throws.
  static const _msLimit = 8640000000000000;

  static LineOrder? _order(Object? value) => LineOrder.values.where((order) => order.name == value).firstOrNull;

  static (String, LineOrder)? _lineEntry(String key, Object? value) => switch (_order(value)) {
    final order? => (key, order),
    null => null,
  };

  static (int, DateTime?)? _folderEntry(String key, Object? value) {
    final id = int.tryParse(key);
    if (id == null) return null;
    if (value == null) return (id, null);
    if (value is! int || value.abs() > _msLimit) return null;
    return (id, DateTime.fromMillisecondsSinceEpoch(value));
  }

  _Values copy() => _Values(
    autoCacheFavourites: autoCacheFavourites,
    autoCacheWifiOnly: autoCacheWifiOnly,
    folderOrder: folderOrder,
    lineOrders: {...lineOrders},
    autoCacheFolders: {...autoCacheFolders},
  );

  Map<String, Object?> toJson() => {
    'autoCacheFavourites': autoCacheFavourites,
    'autoCacheWifiOnly': autoCacheWifiOnly,
    'folderOrder': folderOrder.name,
    if (lineOrders.isNotEmpty) 'lineOrders': {for (final MapEntry(:key, :value) in lineOrders.entries) key: value.name},
    if (autoCacheFolders.isNotEmpty)
      'autoCacheFolders': {
        for (final MapEntry(:key, :value) in autoCacheFolders.entries) '$key': value?.millisecondsSinceEpoch,
      },
  };
}
