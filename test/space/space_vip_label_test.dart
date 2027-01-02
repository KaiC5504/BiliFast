import 'package:bili_core/api.dart';
import 'package:bilifast/shared/theme.dart';
import 'package:bilifast/space/own/own_space_header.dart';
import 'package:bilifast/space/space_header.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

SpaceProfile _profile({required int status, bool own = false}) => SpaceProfile.fromJson({
  'card': {
    'mid': '1',
    'name': '一个名字长到一行放不下的测试账号一个名字长到一行放不下的测试账号',
    'vip': {
      'vipType': 1,
      'vipStatus': status,
      'label': {'image': 'https://i0.hdslb.com/bfs/vip/made-up/label.png'},
    },
  },
}, own: own);

Future<void> _show(WidgetTester tester, Widget header) => tester.pumpWidget(
  Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 440, child: header),
    ),
  ),
);

Widget _others(SpaceProfile profile) => SpaceHeader(
  profile: profile,
  following: false,
  onFollow: () {},
  onFollowed: () {},
  onSoon: () {},
  onFriends: (_) {},
);

void main() {
  testWidgets('a lapsed 大会员\'s space has no label, and a long name takes its room', (tester) async {
    final name = find.byKey(const ValueKey('space-name'));
    final label = find.byKey(const ValueKey('space-vip-label'));

    await _show(tester, _others(_profile(status: 1)));
    expect(label, findsOneWidget);
    final beside = tester.getSize(name).width;

    await _show(tester, _others(_profile(status: 0)));
    expect(label, findsNothing);
    expect(
      tester.getSize(name).width,
      moreOrLessEquals(beside + SpaceTheme.vipLabelGap + SpaceTheme.vipLabelWidth, epsilon: 0.5),
    );
  });

  testWidgets('the own space has no label once 大会员 lapsed', (tester) async {
    final label = find.byKey(const ValueKey('own-space-vip-label'));
    Widget own(int status) => OwnSpaceHeader(
      profile: _profile(status: status, own: true),
      onSoon: () {},
      onFriends: (_) {},
    );

    await _show(tester, own(1));
    expect(label, findsOneWidget);

    await _show(tester, own(0));
    expect(label, findsNothing);
  });
}
