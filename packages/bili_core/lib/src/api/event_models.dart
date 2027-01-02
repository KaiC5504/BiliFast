/// How the iPhone app sorts its events, which also picks the lane they are sent by.
enum AppEventKind {
  page(1),
  click(2),
  show(3);

  const AppEventKind(this.code);

  final int code;
}

/// A page's stay on screen, which its event carries when the page is left.
final class PageStay {
  const PageStay({required this.start, required this.end, this.from = ''});

  final DateTime start;
  final DateTime end;

  /// The page event's id of the page before it, '' when none is known.
  final String from;
}

/// One thing the viewer did, as the iPhone app's event log names it.
final class AppEvent {
  const AppEvent({required this.id, required this.kind, required this.at, required this.fields, this.page});

  /// `tm.recommend.feed-card.0.show`.
  final String id;
  final AppEventKind kind;
  final DateTime at;

  /// The event's own keys and values.
  final Map<String, String> fields;

  /// Set on a page's event only.
  final PageStay? page;
}
