import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// Originals written out under a name people and other apps can read, for sharing and saving: the stored ones are named
/// by a hash, without an extension.
abstract final class OriginalFiles {
  /// A share sheet, or the app it handed a file to, may still read it; past this, writing another deletes it.
  static const keptFor = Duration(hours: 1);

  @visibleForTesting
  static Directory folder = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}bilifast_originals');

  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  static int _serial = 0;

  /// [bytes], the picture at [url], in a file named after it.
  static Future<File> write(String url, Uint8List bytes) async {
    // Its own folder, so two pictures of one name keep it.
    final own = Directory('${folder.path}${Platform.pathSeparator}${sha1.convert(utf8.encode(url))}');
    await _clean(except: own.path);
    await own.create(recursive: true);
    final file = File('${own.path}${Platform.pathSeparator}${_stem(url)}.${extension(bytes) ?? _told(url) ?? 'jpg'}');
    // Renamed into place, as the same picture may be being read by another app.
    final temporary = File('${own.path}${Platform.pathSeparator}${_serial++}.tmp');
    try {
      await temporary.writeAsBytes(bytes);
      return await temporary.rename(file.path);
    } catch (_) {
      await temporary.delete().then<void>((_) {}, onError: (_) {});
      rethrow;
    }
  }

  static Future<void> _clean({required String except}) async {
    final oldest = now().subtract(keptFor);
    try {
      await for (final entity in folder.list(followLinks: false)) {
        if (entity.path == except) continue;
        // A folder's time is that of the last file renamed into it.
        if (!(await entity.stat()).modified.isBefore(oldest)) continue;
        try {
          await entity.delete(recursive: true);
        } on FileSystemException {
          // Still held open by a reader.
        }
      }
    } on FileSystemException {
      // No folder yet.
    }
  }

  static String _stem(String url) {
    final name = Uri.tryParse(url)?.pathSegments.lastOrNull ?? '';
    final stem = name.split('@').first.split('.').first.replaceAll(RegExp('[^A-Za-z0-9_-]'), '');
    if (stem.isEmpty) return 'picture';
    return stem.length > 64 ? stem.substring(0, 64) : stem;
  }

  static String? _told(String url) =>
      RegExp(r'\.(jpg|png|gif|webp|avif|heic)(?:$|[@?])').firstMatch(url.toLowerCase())?.group(1);

  /// The extension [bytes] call for by their first ones; null for a kind not known.
  @visibleForTesting
  static String? extension(Uint8List bytes) {
    bool at(int offset, List<int> magic) =>
        bytes.length >= offset + magic.length &&
        listEquals(Uint8List.sublistView(bytes, offset, offset + magic.length), magic);
    if (at(0, const [0xFF, 0xD8, 0xFF])) return 'jpg';
    if (at(0, const [0x89, 0x50, 0x4E, 0x47])) return 'png';
    if (at(0, 'GIF8'.codeUnits)) return 'gif';
    if (at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits)) return 'webp';
    if (!at(4, 'ftyp'.codeUnits) || bytes.length < 16) return null;
    // The brand, then those it is compatible with: an AVIF's first may be the general 'mif1'.
    final end = ByteData.sublistView(bytes).getUint32(0).clamp(16, bytes.length);
    final brands = {
      for (var offset = 8; offset + 4 <= end; offset += 4)
        if (offset != 12) String.fromCharCodes(bytes, offset, offset + 4),
    };
    if (brands.contains('avif') || brands.contains('avis')) return 'avif';
    return brands.any(_heic.contains) ? 'heic' : null;
  }

  static const _heic = {'heic', 'heix', 'heim', 'heis', 'hevc', 'hevx', 'mif1', 'msf1'};
}
