import 'package:bili_core/logic.dart';
import 'package:test/test.dart';

void main() {
  test('needs VIP from 112', () {
    expect(QualityRules.needsVip(80), isFalse);
    expect(QualityRules.needsVip(111), isFalse);
    expect(QualityRules.needsVip(112), isTrue);
    expect(QualityRules.needsVip(127), isTrue);
  });

  test('auto quality respects VIP', () {
    expect(QualityRules.auto(offered: [120, 116, 80, 64], isVip: false), 80);
    expect(QualityRules.auto(offered: [120, 80], isVip: true), 120);
  });

  test('auto quality picks the highest whatever the order', () {
    expect(QualityRules.auto(offered: [32, 80, 64, 116], isVip: false), 80);
    expect(QualityRules.auto(offered: [32, 80, 64, 116], isVip: true), 116);
  });

  test('auto quality is null when nothing is playable', () {
    expect(QualityRules.auto(offered: [], isVip: true), isNull);
    expect(QualityRules.auto(offered: [120, 116], isVip: false), isNull);
    expect(QualityRules.auto(offered: [126, 125], isVip: false, preferHdr: false), isNull);
  });

  group('优先播放HDR清晰度', () {
    test('on, HDR is the best as before', () {
      expect(QualityRules.auto(offered: [80, 126, 125, 120], isVip: true), 126);
      expect(QualityRules.auto(offered: [80, 126, 125, 120], isVip: true, preferHdr: true), 126);
    });

    test('off, the best below HDR', () {
      expect(QualityRules.auto(offered: [80, 126, 125, 120], isVip: true, preferHdr: false), 120);
      expect(QualityRules.auto(offered: [125, 116, 80], isVip: true, preferHdr: false), 116);
      expect(QualityRules.auto(offered: [127, 126, 120], isVip: true, preferHdr: false), 127, reason: '8K is not HDR');
    });

    test('off, a video offering only HDR still gets its best', () {
      expect(QualityRules.auto(offered: [125, 126], isVip: true, preferHdr: false), 126);
    });

    test('off changes nothing without 大会员', () {
      expect(QualityRules.auto(offered: [126, 125, 120, 80], isVip: false, preferHdr: false), 80);
    });
  });
}
