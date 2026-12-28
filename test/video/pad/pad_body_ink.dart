import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../mixed_lines.dart' show appTheme;

/// An icon as the screen holds it: its widget, its box on the screen and every clip above it.
typedef PlacedIcon = ({String name, Widget widget, Rect box, List<Path> clips});

/// Each of [icons] where the pumped screen has it. Read them all before [cutParts], which pumps over the screen.
List<PlacedIcon> placedIcons(WidgetTester tester, Map<String, Finder> icons) => [
  for (final MapEntry(key: name, value: finder) in icons.entries)
    (
      name: name,
      widget: tester.widget(finder),
      box: tester.getRect(finder),
      clips: _clipsOver(tester.renderObject(finder)),
    ),
];

List<Path> _clipsOver(RenderObject icon) {
  final clips = <Path>[];
  void add(RenderBox box, Path path) => clips.add(path.transform(box.getTransformTo(null).storage));
  for (var node = icon.parent; node != null; node = node.parent) {
    switch (node) {
      case RenderClipRRect(clipBehavior: != Clip.none):
        final radius = node.borderRadius.resolve(TextDirection.ltr);
        add(node, Path()..addRRect(node.clipper?.getClip(node.size) ?? radius.toRRect(Offset.zero & node.size)));
      case RenderClipRect(clipBehavior: != Clip.none):
        add(node, Path()..addRect(node.clipper?.getClip(node.size) ?? Offset.zero & node.size));
      case RenderClipPath(clipBehavior: != Clip.none):
        add(node, node.clipper!.getClip(node.size));
      case RenderClipOval(clipBehavior: != Clip.none):
        add(node, Path()..addOval(Offset.zero & node.size));
      case RenderViewportBase(clipBehavior: != Clip.none):
        add(node, Path()..addRect(Offset.zero & node.size));
    }
  }
  return clips;
}

const _room = 20.0;
const _scale = 4.0;

/// What is wrong with each of [icons], drawn alone with room round it: ink outside its box, or ink a clip above it on
/// the screen cuts. Empty when all of them show whole.
Future<List<String>> cutParts(WidgetTester tester, List<PlacedIcon> icons) async {
  final wrong = <String>[];
  for (final icon in icons) {
    final ink = await _inkOf(tester, icon);
    if (ink == null) {
      wrong.add('${icon.name}: draws nothing');
      continue;
    }
    // A quarter point is a stroke's soft edge at the iPad's 2×.
    if (!(Offset.zero & icon.box.size).inflate(0.25).containsRect(ink)) {
      wrong.add('${icon.name}: ink $ink outside its ${icon.box.size}');
    }
    final onScreen = ink.shift(icon.box.topLeft).deflate(0.25);
    for (final clip in icon.clips) {
      final corners = [onScreen.topLeft, onScreen.topRight, onScreen.bottomLeft, onScreen.bottomRight];
      if (!corners.every(clip.contains)) wrong.add('${icon.name}: cut at $onScreen by ${clip.getBounds()}');
    }
  }
  return wrong;
}

extension on Rect {
  bool containsRect(Rect other) =>
      left <= other.left && top <= other.top && right >= other.right && bottom >= other.bottom;
}

Future<Rect?> _inkOf(WidgetTester tester, PlacedIcon icon) async {
  const key = ValueKey('ink');
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: appTheme(),
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Material(
          type: MaterialType.transparency,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: Padding(
                padding: const EdgeInsets.all(_room),
                child: SizedBox.fromSize(
                  size: icon.box.size,
                  child: KeyedSubtree(key: UniqueKey(), child: icon.widget),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  return tester.runAsync<Rect?>(() async {
    final image = await boundary.toImage(pixelRatio: _scale);
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    var left = image.width, top = image.height, right = -1, bottom = -1;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        if (data.getUint8((y * image.width + x) * 4 + 3) < 64) continue;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    image.dispose();
    if (right < 0) return null;
    return Rect.fromLTRB(
      left / _scale,
      top / _scale,
      (right + 1) / _scale,
      (bottom + 1) / _scale,
    ).shift(const Offset(-_room, -_room));
  });
}
