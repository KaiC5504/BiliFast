import 'dart:math' show max, min;
import 'dart:ui' show PlatformDispatcher;

import 'package:bili_core/api.dart';

import '../app/form_factor.dart';
import 'ios/device_api.g.dart';

/// The phone itself, from DeviceChannel.swift, and its screen's points from [screen].
Future<PhoneFacts> hostPhoneFacts({DeviceHostApi? host, PlatformDispatcher? screen}) async {
  final phone = await (host ?? DeviceHostApi()).phone();
  final points = _points(screen ?? PlatformDispatcher.instance);
  return PhoneFacts.of(
    identifier: phone.identifier,
    osVersion: phone.systemVersion,
    darwin: phone.darwin,
    shortEdge: phone.shortEdge,
    longEdge: phone.longEdge,
    shortPoints: points?.short,
    longPoints: points?.long,
    language: phone.language,
    region: phone.region,
    timeZone: phone.timeZone,
    memory: phone.memory,
  );
}

/// The view's size, which fills the screen on an iPhone. The display's comes second: iOS gives it in the panel's own
/// pixels, which on a mini aren't the ones drawn. Either can still be empty early in a launch.
({int short, int long})? _points(PlatformDispatcher screen) {
  final (view, display) = (screen.implicitView, screen.displays.firstOrNull);
  for (final (size, ratio) in [
    (view?.physicalSize, view?.devicePixelRatio),
    (display?.size, display?.devicePixelRatio),
  ]) {
    if (size == null || size.isEmpty || ratio == null || ratio <= 0) continue;
    final (width, height) = ((size.width / ratio).round(), (size.height / ratio).round());
    return (short: min(width, height), long: max(width, height));
  }
  return null;
}

/// What a launch asks for the phone's facts: nothing on the iPad, whose calls name [PhoneFacts.recorded].
Future<PhoneFacts> Function()? phoneFactsFor(FormFactor device) => device.isPad ? null : hostPhoneFacts;
