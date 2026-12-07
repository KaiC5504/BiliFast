import 'dart:ui' show Color;

import 'package:bili_core/api.dart' show SponsorCategory;

import '../shared/theme.dart';

/// What the player does with a category's segments: [auto] skips (mutes, or jumps to a point) by itself and says so
/// with 撤销; [manual] offers it in a note; [mark] only marks the bar; [off] ignores them.
enum SkipMode { auto, manual, mark, off }

/// Each category's name, colour, the modes it offers and its default, as 空降助手 settings show them.
extension SponsorLook on SponsorCategory {
  String get label => switch (this) {
    SponsorCategory.sponsor => '恰饭广告',
    SponsorCategory.selfpromo => '自我推广',
    SponsorCategory.interaction => '三连提醒',
    SponsorCategory.intro => '片头',
    SponsorCategory.outro => '片尾',
    SponsorCategory.preview => '回顾预告',
    SponsorCategory.padding => '前后黑屏',
    SponsorCategory.musicOfftopic => '非音乐部分',
    SponsorCategory.filler => '闲聊离题',
    SponsorCategory.jumpscare => '惊吓片段',
    SponsorCategory.poiHighlight => '精彩时刻',
  };

  Color get color => switch (this) {
    SponsorCategory.sponsor => SponsorTheme.sponsor,
    SponsorCategory.selfpromo => SponsorTheme.selfpromo,
    SponsorCategory.interaction => SponsorTheme.interaction,
    SponsorCategory.intro => SponsorTheme.intro,
    SponsorCategory.outro => SponsorTheme.outro,
    SponsorCategory.preview => SponsorTheme.preview,
    SponsorCategory.padding => SponsorTheme.padding,
    SponsorCategory.musicOfftopic => SponsorTheme.musicOfftopic,
    SponsorCategory.filler => SponsorTheme.filler,
    SponsorCategory.jumpscare => SponsorTheme.jumpscare,
    SponsorCategory.poiHighlight => SponsorTheme.poiHighlight,
  };

  /// 惊吓片段 is only ever muted, so it has no manual mode.
  List<SkipMode> get modes =>
      this == SponsorCategory.jumpscare ? const [SkipMode.auto, SkipMode.mark, SkipMode.off] : SkipMode.values;

  /// The browser plugin's defaults.
  SkipMode get defaultMode => switch (this) {
    SponsorCategory.sponsor ||
    SponsorCategory.padding ||
    SponsorCategory.musicOfftopic ||
    SponsorCategory.jumpscare => SkipMode.auto,
    SponsorCategory.selfpromo ||
    SponsorCategory.interaction ||
    SponsorCategory.intro ||
    SponsorCategory.outro ||
    SponsorCategory.poiHighlight => SkipMode.manual,
    SponsorCategory.preview => SkipMode.mark,
    SponsorCategory.filler => SkipMode.off,
  };

  /// The mode's words in this category's row and choice page.
  String modeLabel(SkipMode mode) => switch ((this, mode)) {
    (SponsorCategory.jumpscare, SkipMode.auto) => '自动静音',
    (SponsorCategory.poiHighlight, SkipMode.auto) => '自动跳转',
    (SponsorCategory.poiHighlight, SkipMode.manual) => '提示跳转',
    (_, SkipMode.auto) => '自动跳过',
    (_, SkipMode.manual) => '手动跳过',
    (_, SkipMode.mark) => '仅标记',
    (_, SkipMode.off) => '关闭',
  };
}
