import 'package:bili_core/devlog.dart';
import 'package:bilifast/history/history_model.dart';
import 'package:bilifast/video/page_api.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../packages/bili_core/test/api/phone_lists_fakes.dart';
import 'history_fakes.dart';

void main() {
  final watched = [
    for (var i = 0; i < 7; i++)
      Watched(900 + i, viewAt: wall(19, 9, 0) - i * 4 * 3600, progress: i == 1 ? -1 : 30, gone: i == 2),
  ];

  HistoryModel model(ListsHttp http) {
    final model = HistoryModel(
      api: ClientPageApi(listsClient(http)),
      isLoggedIn: () => true,
      now: () => wallTime(19, 9, 8),
      utcOffset: testOffset,
      logger: Logger(session: 'test'),
    );
    addTearDown(model.dispose);
    return model;
  }

  test('the page’s list by the app: every row once, in its day, to the end', () async {
    final http = ListsHttp()..watched = watched;
    final history = model(http);
    await history.list.start();
    while (history.list.canLoadMore) {
      await history.list.loadMore();
    }
    expect(http.paths, List.filled(3, phoneHistory));
    expect([for (final item in history.list.items) item.aid], [for (final row in watched) row.aid]);
    expect(
      {for (final section in history.sections) section.title: section.items.length},
      {HistoryModel.today: 3, HistoryModel.yesterday: 4},
    );
    final [first, finished, gone, ...] = history.list.items;
    expect((HistoryModel.progressLabel(first), HistoryModel.route(first).cid), ('00:30/05:00', 1900));
    expect((HistoryModel.progressLabel(finished), HistoryModel.route(finished).start), ('已看完', 0));
    expect((HistoryModel.progressFraction(gone), HistoryModel.route(gone).cid), (0, null));
  });

  test('a page the website answers in the middle repeats and skips nothing', () async {
    final http = ListsHttp()..watched = watched;
    http.instead = (request) =>
        request.url.path == phoneHistory && http.asked.length == 2 ? ListsHttp.status(request, 500) : null;
    final history = model(http);
    await history.list.start();
    while (history.list.canLoadMore) {
      await history.list.loadMore();
    }
    expect(http.paths, [phoneHistory, phoneHistory, webHistory, phoneHistory]);
    expect([for (final item in history.list.items) item.aid], [for (final row in watched) row.aid]);
  });
}
