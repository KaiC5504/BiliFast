import '../api/track_selector.dart';

abstract final class QualityRules {
  /// Bilibili's qn values from 112 (1080P+) up are paid-member only.
  static bool needsVip(int qn) => qn >= 112;

  /// The best quality the account may play. Without [preferHdr] 真彩 HDR and 杜比视界 are passed over unless they are
  /// all it may play, as [TrackSelector.choose] passes them over.
  static int? auto({required List<int> offered, required bool isVip, bool preferHdr = true}) {
    int? best;
    int? bestHdr;
    for (final qn in offered) {
      if (!isVip && needsVip(qn)) continue;
      if (!preferHdr && TrackSelector.isHdr(qn)) {
        if (bestHdr == null || qn > bestHdr) bestHdr = qn;
      } else if (best == null || qn > best) {
        best = qn;
      }
    }
    return best ?? bestHdr;
  }
}
