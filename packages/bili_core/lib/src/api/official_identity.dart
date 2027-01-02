import 'app_signer.dart';
import 'phone_facts.dart';

/// The iPhone identity's fixed labels, the same for every install: the app version and store channel its calls were
/// read from. The phone's own are [PhoneFacts].
abstract final class IphoneLabels {
  static const build = '92301100';
  static const version = '9.23.1';
  static const channel = 'pink_overseas';

  /// The stream formats it asks for, in every call that brings streams.
  static const fnval = 17364;
}

/// Which official app a call is made as: its signing pair and the labels sent with every call. A token only works
/// with the pair that issued it, so every `AppToken` keeps the identity of its login.
enum OfficialIdentity {
  /// The Android app 8.43.0 on the HD pair (PiliPlus's): logins off iOS, and tokens stored without an identity.
  android,

  /// The iPhone app 9.23.1, as its own requests go out (docs/reference/official-iphone-calls.md).
  iphone;

  /// A stored token's identity; one stored before identities existed is the Android app's.
  static OfficialIdentity named(String? name) => name == iphone.name ? iphone : android;

  AppSigner get signer => switch (this) {
    android => AppSigner.android,
    iphone => AppSigner.iphone,
  };
}
