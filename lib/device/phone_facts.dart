import 'package:bili_core/api.dart';

import '../app/form_factor.dart';
import 'ios/device_api.g.dart';

/// The phone itself, from DeviceChannel.swift.
Future<PhoneFacts> hostPhoneFacts({DeviceHostApi? host}) async {
  final phone = await (host ?? DeviceHostApi()).phone();
  return PhoneFacts.of(
    identifier: phone.identifier,
    osVersion: phone.systemVersion,
    darwin: phone.darwin,
    shortEdge: phone.shortEdge,
    longEdge: phone.longEdge,
    language: phone.language,
    region: phone.region,
    timeZone: phone.timeZone,
    memory: phone.memory,
  );
}

/// What a launch asks for the phone's facts: nothing on the iPad, whose calls name [PhoneFacts.recorded].
Future<PhoneFacts> Function()? phoneFactsFor(FormFactor device) => device.isPad ? null : hostPhoneFacts;
