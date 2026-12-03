import 'dart:convert';
import 'dart:io';

import 'package:bili_core/devlog.dart';
import 'package:bilifast/app/interface_prefs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory folder;
  late String path;
  late MemorySink sink;
  late Logger logger;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('interface_prefs');
    path = '${folder.path}${Platform.pathSeparator}interface_prefs.json';
    sink = MemorySink();
    logger = Logger(session: 'test')..add(sink);
  });

  tearDown(() => folder.deleteSync(recursive: true));

  String logged() => sink.events.map((event) => '${event.toJson()}').join();

  test('液态玻璃底栏 starts off, with no file and in memory', () async {
    expect(InterfacePrefs.memory().glassBar, isFalse);
    expect((await InterfacePrefs.load(path, logger: logger)).glassBar, isFalse);
    expect((await InterfacePrefs.load(null, logger: logger)).glassBar, isFalse);
    expect(File(path).existsSync(), isFalse, reason: 'nothing is written until it changes');
  });

  test('turned on, it is on at the next launch and listeners hear it; off again, off', () async {
    final prefs = await InterfacePrefs.load(path, logger: logger);
    var heard = 0;
    prefs.addListener(() => heard++);
    await prefs.setGlassBar(true);
    expect(heard, 1);
    expect(jsonDecode(File(path).readAsStringSync()), {'glassBar': true});
    expect(File('$path.tmp').existsSync(), isFalse, reason: 'written beside it, then renamed over it');
    expect((await InterfacePrefs.load(path, logger: logger)).glassBar, isTrue);

    await prefs.setGlassBar(false);
    expect(heard, 2);
    expect((await InterfacePrefs.load(path, logger: logger)).glassBar, isFalse);
  });

  test('the same value again writes nothing and tells no one', () async {
    final prefs = await InterfacePrefs.load(path, logger: logger);
    var heard = 0;
    prefs.addListener(() => heard++);
    await prefs.setGlassBar(false);
    expect(heard, 0);
    expect(File(path).existsSync(), isFalse);
  });

  test('forced on for a run, it is on and nothing the run chooses is saved', () async {
    final prefs = await InterfacePrefs.load(path, logger: logger);
    var heard = 0;
    prefs.addListener(() => heard++);
    prefs.forceGlassBar();
    expect(prefs.glassBar, isTrue);
    expect(heard, 1);
    await prefs.setGlassBar(false);
    await prefs.settle();
    expect(prefs.glassBar, isFalse);
    expect(File(path).existsSync(), isFalse);
  });

  test('a write that fails puts the old value back, told, and is logged without its path', () async {
    final blocker = File('${folder.path}${Platform.pathSeparator}blocker')..writeAsStringSync('');
    final blocked = '${blocker.path}${Platform.pathSeparator}interface_prefs.json';
    final prefs = await InterfacePrefs.load(blocked, logger: logger);
    var heard = 0;
    prefs.addListener(() => heard++);
    await expectLater(prefs.setGlassBar(true), throwsA(isA<FileSystemException>()));
    expect(prefs.glassBar, isFalse);
    expect(heard, 2);
    expect(logged(), contains('interface prefs not saved'));
    expect(logged(), isNot(contains('blocker')));

    blocker.deleteSync();
    await prefs.setGlassBar(true);
    expect(jsonDecode(File(blocked).readAsStringSync()), {'glassBar': true});
  });

  test('an unreadable file is set aside as .bad and the bar is stock, its text never logged', () async {
    File(path).writeAsStringSync('{"glassBar": tru');
    final prefs = await InterfacePrefs.load(path, logger: logger);
    expect(prefs.glassBar, isFalse);
    expect(File('$path.bad').existsSync(), isTrue);
    expect(File(path).existsSync(), isFalse);
    expect(logged(), contains('interface prefs unreadable'));
    expect(logged(), isNot(contains('tru')));
  });

  test('a value of the wrong type falls back to off, logged by its key', () async {
    File(path).writeAsStringSync('{"glassBar": "on"}');
    final prefs = await InterfacePrefs.load(path, logger: logger);
    expect(prefs.glassBar, isFalse);
    expect(logged(), contains('interface prefs value ignored'));
    expect(logged(), contains('glassBar'));
  });
}
