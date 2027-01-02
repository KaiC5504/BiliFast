import 'package:flutter/widgets.dart';

import '../app/swipe_back_route.dart';
import 'friends_page.dart';

/// The two tabs of 我的好友 (163, 165) and Ta的好友 (317, 318).
enum FriendsTab {
  following('关注'),
  fans('粉丝');

  const FriendsTab(this.label);

  final String label;
}

/// Opens 我的好友 on [tab], from 我的's 关注 and 粉丝 counts and the own space's; with an [owner], that person's Ta的好友,
/// from their space's.
Future<void> openFriends(BuildContext context, {FriendsTab tab = FriendsTab.following, int? owner}) =>
    Navigator.of(context).push(
      SwipeBackPageRoute<void>(
        builder: (_) => FriendsPage(initialTab: tab, owner: owner),
      ),
    );
