import 'package:bili_core/api.dart' show OfficialKind, StaffMember, UploaderCard, VideoDetail;
import 'package:bili_core/logic.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/widgets.dart';

import '../../shared/remote_image.dart';
import '../../shared/theme.dart';
import '../../space/uploader_tap.dart';
import '../actions/video_actions.dart';

/// The uploader row's sizes, the iPhone's (03) or the iPad's info card's.
enum UploaderMetrics {
  phone(
    gutter: BiliMetrics.gutter,
    top: IntroTheme.uploaderTop,
    avatar: IntroTheme.avatar,
    badge: IntroTheme.badge,
    nameText: IntroTheme.nameText,
    nameLine: IntroTheme.nameLine,
    fansText: IntroTheme.fansText,
    fansLine: IntroTheme.fansLine,
    followHeight: IntroTheme.followHeight,
  ),

  /// + 关注 follows the name here, where the iPhone's ends the row.
  pad(
    gutter: PadIslandTheme.infoInset,
    top: PadBodyTheme.uploaderTop,
    avatar: PadBodyTheme.avatar,
    badge: PadBodyTheme.badge,
    nameText: PadBodyTheme.nameText,
    nameLine: PadBodyTheme.nameLine,
    fansText: PadBodyTheme.fansText,
    fansLine: PadBodyTheme.fansLine,
    followHeight: PadBodyTheme.followHeight,
  );

  const UploaderMetrics({
    required this.gutter,
    required this.top,
    required this.avatar,
    required this.badge,
    required this.nameText,
    required this.nameLine,
    required this.fansText,
    required this.fansLine,
    required this.followHeight,
  });

  final double gutter;
  final double top;
  final double avatar;
  final double badge;
  final double nameText;
  final double nameLine;
  final double fansText;
  final double fansLine;
  final double followHeight;
}

/// The uploader (03): avatar with its verification badge, the name (pink for 大会员), 粉丝 and 视频, and the 关注 pill;
/// a 联合投稿 shows its staff instead. The face and the name are one tap, [openUploader]'s.
class UploaderRow extends StatelessWidget {
  const UploaderRow({
    super.key,
    required this.detail,
    this.card,
    this.actions,
    this.metrics = UploaderMetrics.phone,
    this.trailing,
  });

  final VideoDetail detail;

  /// The uploader's card (fans, videos, 大会员), null until it arrives.
  final UploaderCard? card;

  /// 关注 belongs to the actions; before they exist the pill shows the card's state.
  final VideoActions? actions;
  final UploaderMetrics metrics;

  /// At the row's end, after 关注: the iPad's 点我发弹幕.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final follow = _FollowListener(
      actions: actions,
      cardFollowing: card?.following ?? false,
      height: metrics.followHeight,
    );
    // A lone staff member is just the uploader.
    final body = detail.staff.length > 1
        ? _StaffRow(staff: detail.staff, follow: follow, trailing: trailing)
        : _single(follow);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1,
      child: Padding(
        padding: EdgeInsets.only(left: metrics.gutter, right: metrics.gutter, top: metrics.top),
        child: body,
      ),
    );
  }

  Widget _single(Widget follow) {
    final card = this.card;
    final name = _or(card?.name, detail.owner.name);
    final face = _or(card?.face, detail.owner.face);
    final names = _NameAndCounts(name: name, card: card, metrics: metrics);
    final pad = metrics == UploaderMetrics.pad;
    const gap = SizedBox(width: IntroTheme.avatarGap);
    final target = _UploaderTarget(
      key: const ValueKey('uploader-open'),
      uploader: UploaderRef(mid: detail.owner.mid, name: name, face: face),
      value: card == null ? null : _counts(card),
      child: Row(
        mainAxisSize: pad ? MainAxisSize.min : MainAxisSize.max,
        children: [
          _Avatar(face: face, official: card?.official ?? OfficialKind.none, metrics: metrics),
          gap,
          pad ? Flexible(child: names) : Expanded(child: names),
        ],
      ),
    );
    return SizedBox(
      height: metrics.avatar,
      child: Row(
        children: [
          if (pad)
            Expanded(
              child: Row(
                children: [
                  Flexible(child: target),
                  gap,
                  follow,
                ],
              ),
            )
          else ...[
            Expanded(child: target),
            gap,
            follow,
          ],
          if (trailing case final trailing?) ...[gap, trailing],
        ],
      ),
    );
  }
}

String _counts(UploaderCard card) => '${CountFormat.short(card.fans)}粉丝  ${CountFormat.short(card.videos)}视频';

/// A face with its name: the page's uploader sheet, or the space where there is none. One VoiceOver stop, read as
/// the name.
class _UploaderTarget extends StatelessWidget {
  const _UploaderTarget({super.key, required this.uploader, this.value, required this.child});

  final UploaderRef uploader;

  /// What VoiceOver reads after the name: the counts, or a staff member's role.
  final String? value;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final open = uploader.mid > 0 ? () => openUploader(context, uploader) : null;
    return Semantics(
      container: true,
      button: open != null,
      label: uploader.name,
      value: value,
      onTap: open,
      excludeSemantics: true,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: open, child: child),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.face, required this.official, required this.metrics});

  final String face;
  final OfficialKind official;
  final UploaderMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final badge = switch (official) {
      OfficialKind.person => IntroTheme.badgePerson,
      OfficialKind.organisation => IntroTheme.badgeOrganisation,
      OfficialKind.none => null,
    };
    return SizedBox.square(
      dimension: metrics.avatar,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: ClipOval(child: RemoteImage.avatar(face))),
          if (badge != null)
            Positioned(
              right: -IntroTheme.badgeRing,
              bottom: -IntroTheme.badgeRing,
              child: ExcludeSemantics(
                child: VerifiedBadge(color: badge, size: metrics.badge),
              ),
            ),
        ],
      ),
    );
  }
}

/// The bolt disc on a verified uploader's avatar, ringed in the page's white so it reads over any face.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, required this.color, this.size = IntroTheme.badge});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size + IntroTheme.badgeRing * 2,
    height: size + IntroTheme.badgeRing * 2,
    padding: const EdgeInsets.all(IntroTheme.badgeRing),
    decoration: BoxDecoration(color: BiliColors.card, shape: BoxShape.circle),
    child: CustomPaint(painter: _BoltPainter(color)),
  );
}

class _BoltPainter extends CustomPainter {
  const _BoltPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas.drawCircle(size.center(Offset.zero), side / 2, Paint()..color = color);
    // Traced on 03 at 10×, as fractions of the disc.
    Offset p(double x, double y) => Offset(x * side, y * side);
    final bolt = Path()
      ..addPolygon([p(0.6, 0.19), p(0.25, 0.53), p(0.47, 0.53), p(0.42, 0.81), p(0.77, 0.46), p(0.55, 0.46)], true);
    canvas.drawPath(bolt, Paint()..color = IntroTheme.badgeBolt);
  }

  @override
  bool shouldRepaint(_BoltPainter oldDelegate) => oldDelegate.color != color;
}

/// The name and the counts sit on fixed lines, so the counts arriving later fade in without moving the name.
class _NameAndCounts extends StatelessWidget {
  const _NameAndCounts({required this.name, required this.card, required this.metrics});

  final String name;
  final UploaderCard? card;
  final UploaderMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final card = this.card;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final pad = metrics == UploaderMetrics.pad;
    final nameStyle = TextStyle(
      fontFamily: BiliFonts.family,
      fontFamilyFallback: BiliFonts.fallback,
      fontSize: metrics.nameText,
      height: metrics.nameLine / metrics.nameText,
      leadingDistribution: TextLeadingDistribution.even,
      fontWeight: pad ? FontWeight.w600 : null,
      color: card?.isVip == true ? BiliColors.pink : (pad ? BiliColors.text : IntroTheme.name),
    );
    final countsStyle = TextStyle(
      fontFamily: BiliFonts.family,
      fontSize: metrics.fansText,
      height: metrics.fansLine / metrics.fansText,
      leadingDistribution: TextLeadingDistribution.even,
      color: BiliColors.secondaryText,
    );
    final nameText = AnimatedDefaultTextStyle(
      duration: animate ? const Duration(milliseconds: 200) : Duration.zero,
      // It replaces the page's style rather than merging with it, so it carries the fallback itself.
      style: nameStyle,
      child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, strutStyle: BiliFonts.strut(nameStyle)),
    );
    final counts = AnimatedOpacity(
      opacity: card == null ? 0 : 1,
      duration: animate ? const Duration(milliseconds: 220) : Duration.zero,
      curve: Curves.easeOut,
      child: Text.rich(
        apartFromHan(card == null ? '' : _counts(card), IntroTheme.fansHanGap),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: countsStyle,
        strutStyle: BiliFonts.strut(countsStyle),
      ),
    );
    if (pad) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: metrics.nameLine, child: nameText),
          SizedBox(height: metrics.fansLine, child: counts),
        ],
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: IntroTheme.nameCentre - IntroTheme.nameLine / 2,
          height: IntroTheme.nameLine,
          child: nameText,
        ),
        Positioned(
          left: 0,
          right: 0,
          top: IntroTheme.fansCentre - IntroTheme.fansLine / 2,
          height: IntroTheme.fansLine,
          child: counts,
        ),
      ],
    );
  }
}

/// 联合投稿: the members side by side, each avatar over the name and the role, scrolling when they don't fit.
class _StaffRow extends StatelessWidget {
  const _StaffRow({required this.staff, required this.follow, this.trailing});

  final List<StaffMember> staff;
  final Widget follow;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontFamily: BiliFonts.family, leadingDistribution: TextLeadingDistribution.even);
    final nameStyle = style.copyWith(
      fontSize: IntroTheme.staffNameText,
      height: IntroTheme.staffLine / IntroTheme.staffNameText,
      color: IntroTheme.name,
    );
    final roleStyle = style.copyWith(
      fontSize: IntroTheme.staffRoleText,
      height: IntroTheme.staffRoleLine / IntroTheme.staffRoleText,
      color: BiliColors.secondaryText,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: trailing == null ? Clip.none : Clip.hardEdge,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: IntroTheme.staffSpacing,
              children: [
                for (final member in staff)
                  _UploaderTarget(
                    key: ValueKey('uploader-open-${member.mid}'),
                    uploader: UploaderRef(mid: member.mid, name: member.name, face: member.face),
                    value: member.title,
                    child: SizedBox(
                      width: IntroTheme.staffWidth,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox.square(
                            dimension: IntroTheme.staffAvatar,
                            child: ClipOval(child: RemoteImage.avatar(member.face)),
                          ),
                          const SizedBox(height: IntroTheme.staffNameTop),
                          Text(
                            member.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: nameStyle,
                            strutStyle: BiliFonts.strut(nameStyle),
                          ),
                          Text(
                            member.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: roleStyle,
                            strutStyle: BiliFonts.strut(roleStyle),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: IntroTheme.avatarGap),
        // Level with the avatars, where the single row has it.
        SizedBox(
          height: IntroTheme.staffAvatar,
          child: Center(child: follow),
        ),
        if (trailing case final trailing?) ...[
          const SizedBox(width: IntroTheme.avatarGap),
          SizedBox(
            height: IntroTheme.staffAvatar,
            child: OverflowBox(
              minHeight: 0,
              maxHeight: double.infinity,
              fit: OverflowBoxFit.deferToChild,
              child: trailing,
            ),
          ),
        ],
      ],
    );
  }
}

class _FollowListener extends StatelessWidget {
  const _FollowListener({required this.actions, required this.cardFollowing, required this.height});

  final VideoActions? actions;
  final bool cardFollowing;
  final double height;

  @override
  Widget build(BuildContext context) {
    final actions = this.actions;
    if (actions == null) return FollowPill(following: cardFollowing, onTap: null, height: height);
    return ListenableBuilder(
      listenable: actions,
      builder: (context, _) => FollowPill(following: actions.following, onTap: actions.tapFollow, height: height),
    );
  }
}

/// 03's pink "+ 关注", or the grey 已关注; the change cross-fades.
class FollowPill extends StatefulWidget {
  const FollowPill({super.key, required this.following, required this.onTap, this.height = IntroTheme.followHeight});

  final bool following;
  final double height;

  /// Null before the actions exist: the pill shows, but a tap does nothing.
  final VoidCallback? onTap;

  @override
  State<FollowPill> createState() => _FollowPillState();
}

class _FollowPillState extends State<FollowPill> {
  bool _pressed = false;

  void _press(bool pressed) {
    if (_pressed != pressed && widget.onTap != null) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final following = widget.following;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final duration = animate ? const Duration(milliseconds: 220) : Duration.zero;
    final ink = following ? IntroTheme.followedText : BiliColors.onPink;
    final label = Text(
      following ? '已关注' : '关注',
      style: TextStyle(fontFamily: BiliFonts.family, fontSize: IntroTheme.followText, height: 1, color: ink),
    );
    return Semantics(
      button: true,
      label: following ? '已关注' : '关注',
      onTap: widget.onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? IntroTheme.followPressedScale : 1,
          duration: animate ? const Duration(milliseconds: 120) : Duration.zero,
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOut,
            width: IntroTheme.followWidth,
            height: widget.height,
            decoration: BoxDecoration(
              color: following ? IntroTheme.followedFill : BiliColors.pink,
              borderRadius: BorderRadius.circular(widget.height / 2),
            ),
            alignment: Alignment.center,
            child: AnimatedSwitcher(
              duration: duration,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(animation), child: child),
              ),
              child: following
                  ? KeyedSubtree(key: const ValueKey('followed'), child: label)
                  : Row(
                      key: const ValueKey('follow'),
                      mainAxisSize: MainAxisSize.min,
                      spacing: IntroTheme.followPlusGap,
                      children: [
                        CustomPaint(size: const Size.square(IntroTheme.followPlus), painter: _PlusPainter(ink)),
                        label,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlusPainter extends CustomPainter {
  const _PlusPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = IntroTheme.followPlusStroke;
    final centre = size.center(Offset.zero);
    canvas
      ..drawLine(Offset(0, centre.dy), Offset(size.width, centre.dy), line)
      ..drawLine(Offset(centre.dx, 0), Offset(centre.dx, size.height), line);
  }

  @override
  bool shouldRepaint(_PlusPainter oldDelegate) => oldDelegate.color != color;
}

/// A card can come back with an empty name or face; the view's owner then stands in.
String _or(String? fromCard, String fromView) => fromCard == null || fromCard.isEmpty ? fromView : fromCard;

/// PingFang on iOS sets digits and Latin letters a little apart from the Chinese they meet ("9815 粉丝"); Flutter's
/// layout sets them touching, so each meeting gets [gap] more.
TextSpan apartFromHan(String text, double gap) {
  if (gap == 0) return TextSpan(text: text);
  bool han(int unit) => (unit >= 0x4E00 && unit <= 0x9FFF) || (unit >= 0x3400 && unit <= 0x4DBF);
  bool latin(int unit) =>
      (unit >= 0x30 && unit <= 0x39) || (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);
  final spans = <TextSpan>[];
  var start = 0;
  for (var i = 0; i + 1 < text.length; i++) {
    final a = text.codeUnitAt(i), b = text.codeUnitAt(i + 1);
    if ((latin(a) && han(b)) || (han(a) && latin(b))) {
      spans
        ..add(TextSpan(text: text.substring(start, i)))
        ..add(
          TextSpan(
            text: text[i],
            style: TextStyle(letterSpacing: gap),
          ),
        );
      start = i + 1;
    }
  }
  spans.add(TextSpan(text: text.substring(start)));
  return TextSpan(children: spans);
}
