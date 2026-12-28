import 'package:flutter/material.dart';

import '../../shared/remote_image.dart';
import '../../shared/theme.dart';
import '../../skin/skin.dart';
import '../home_tab_bar.dart';
import '../tab_bar_icons.dart';

/// The iPad's five places, on the page left of the sheet in place of the iPhone's bottom bar: the account's avatar over
/// 首页, 关注, the pink +, 消息 and 我的 with the bar's own icons and red counts, the chosen one on a card. A [skin] that
/// dresses the bar gives its icons and label colours, never its picture.
class PadRail extends StatelessWidget {
  const PadRail({
    super.key,
    required this.selected,
    required this.onTap,
    required this.onAvatar,
    this.face,
    this.skin,
    this.messageBadge = 0,
    this.followBadge = 0,
  });

  final HomeTab selected;
  final ValueChanged<HomeTab> onTap;
  final VoidCallback onAvatar;

  /// The account's face; a grey head without one.
  final String? face;
  final Skin? skin;

  /// 消息's and 关注's red counts; none at 0.
  final int messageBadge;
  final int followBadge;

  @override
  Widget build(BuildContext context) {
    final skin = HomeTabBar.dresses(this.skin) ? this.skin : null;
    return SkinDecodeGate(
      pictures: skin == null ? const [] : HomeTabBar.iconStills(skin),
      builder: (context, decoded) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _avatar(),
          const SizedBox(height: PadIslandTheme.railAvatarGap),
          for (final tab in HomeTab.values) ...[
            if (tab != HomeTab.values.first) const SizedBox(height: PadIslandTheme.railPlaceGap),
            _RailPlace(
              tab: tab,
              selected: tab == selected,
              onTap: () => onTap(tab),
              skin: decoded ? skin : null,
              count: switch (tab) {
                HomeTab.messages => messageBadge,
                HomeTab.follow => followBadge,
                _ => 0,
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _avatar() {
    final url = face;
    return Semantics(
      button: true,
      label: '账号',
      child: GestureDetector(
        key: const ValueKey('rail-avatar'),
        behavior: HitTestBehavior.opaque,
        onTap: onAvatar,
        child: SizedBox(
          width: PadIslandTheme.railPlace,
          height: PadIslandTheme.railAvatar,
          child: Center(
            child: ClipOval(
              child: SizedBox.square(
                dimension: PadIslandTheme.railAvatar,
                child: url != null && url.isNotEmpty
                    ? RemoteImage.avatar(url)
                    : ColoredBox(
                        color: PadIslandTheme.card,
                        child: Icon(
                          Icons.person,
                          size: PadIslandTheme.railAvatar * 0.55,
                          color: BiliColors.secondaryText,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A glyph over its label, on a card while [selected]; or the + alone.
class _RailPlace extends StatelessWidget {
  const _RailPlace({
    required this.tab,
    required this.selected,
    required this.onTap,
    required this.count,
    required this.skin,
  });

  final HomeTab tab;
  final bool selected;
  final VoidCallback onTap;
  final int count;
  final Skin? skin;

  bool get _post => tab == HomeTab.post;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: tab.label,
    value: count > 0 ? TabCount.label(count) : null,
    child: GestureDetector(
      key: ValueKey('home-tab-${tab.name}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ExcludeSemantics(
        child: SizedBox(
          width: PadIslandTheme.railPlace,
          height: _post ? PadRailTheme.postHeight : PadRailTheme.placeHeight,
          child: _post ? Center(child: _postButton()) : _place(),
        ),
      ),
    ),
  );

  Widget _postButton() {
    final pub = skin?.pubButton;
    return SizedBox.square(
      dimension: PadIslandTheme.railPost,
      child: pub == null
          ? const HomeTabIcon(HomeTab.post)
          : KeyedSubtree(key: const ValueKey('home-tab-post-skin'), child: SkinPicture(pub)),
    );
  }

  Widget _place() {
    final skin = this.skin;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (selected)
          Positioned.fill(
            child: DecoratedBox(
              key: const ValueKey('home-tab-pill'),
              decoration: BoxDecoration(
                color: PadIslandTheme.card,
                borderRadius: BorderRadius.circular(PadIslandTheme.railPlaceRadius),
                boxShadow: PadIslandTheme.shadow,
              ),
            ),
          ),
        Positioned(
          top: skin == null ? PadIslandTheme.railPlacePadding : PadRailTheme.skinIconTop,
          left: 0,
          right: 0,
          child: Center(child: skin == null ? _icon() : _skinIcon(skin)),
        ),
        Positioned(
          top: PadRailTheme.labelTop,
          left: 0,
          right: 0,
          height: PadRailTheme.labelLine,
          child: Text(
            tab.label,
            textAlign: TextAlign.center,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontFamily: BiliFonts.family,
              fontSize: PadIslandTheme.railLabel,
              fontWeight: FontWeight.w500,
              height: PadRailTheme.labelLine / PadIslandTheme.railLabel,
              leadingDistribution: TextLeadingDistribution.even,
              letterSpacing: 0,
              color: _labelColour(),
            ),
          ),
        ),
        if (count > 0)
          Positioned(
            top: skin == null ? PadIslandTheme.railPlacePadding : PadRailTheme.skinCountTop,
            left: 0,
            right: 0,
            child: Center(
              child: Transform.translate(
                offset: const Offset(PadRailTheme.countRight, 0),
                child: FractionalTranslation(
                  translation: const Offset(0, -0.5),
                  child: TabCount(count, key: ValueKey('home-tab-${tab.name}-count')),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _icon() => SizedBox.square(
    dimension: PadIslandTheme.railIcon,
    child: HomeTabIcon(tab, selected: selected),
  );

  Widget _skinIcon(Skin skin) => SizedBox(
    key: ValueKey('home-tab-${tab.name}-skin'),
    width: PadRailTheme.skinIconWidth,
    height: PadRailTheme.skinIconHeight,
    child: SkinTabIcon(
      icon: skin.tailIcons[tab.skinIcon!],
      selectedIcon: skin.tailIconsSelected[tab.skinIcon!],
      selected: selected,
      loop: skin.equip.colors.tailIconCycle,
      rise: skin.equip.colors.tailIconAnimated,
    ),
  );

  Color _labelColour() {
    final stock = selected ? HomeTabBarTheme.selected : HomeTabBarTheme.label;
    final ink = selected ? skin?.tailColorSelected : skin?.tailColor;
    if (ink == null) return stock;
    final light = ink.computeLuminance() + 0.05;
    final ground = (selected ? PadIslandTheme.card : PadIslandTheme.page).computeLuminance() + 0.05;
    final contrast = light > ground ? light / ground : ground / light;
    return contrast >= PadRailTheme.labelContrast ? ink : stock;
  }
}
