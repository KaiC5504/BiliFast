import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../danmaku/danmaku_layer.dart' show videoPicture;
import '../player/bili_player.dart' show FitMode;
import '../shared/theme.dart';
import '../video/player_session.dart';
import 'landscape_chrome.dart' show fullScreenStrut, fullScreenText, latinSpacedFromChinese;
import 'player_notes.dart';

/// A note's box and words: 274's at full screen's bottom left, or 307's centred over the video.
enum NoteLook {
  corner(
    height: PlayerNotesTheme.height,
    radius: PlayerNotesTheme.radius,
    fill: PlayerNotesTheme.fill,
    text: PlayerNotesTheme.text,
    inset: PlayerNotesTheme.inset,
    textDrop: PlayerNotesTheme.textDrop,
  ),
  centred(
    height: CentredNoteTheme.height,
    radius: CentredNoteTheme.radius,
    fill: CentredNoteTheme.fill,
    text: CentredNoteTheme.text,
    inset: CentredNoteTheme.inset,
    textDrop: CentredNoteTheme.textDrop,
  );

  const NoteLook({
    required this.height,
    required this.radius,
    required this.fill,
    required this.text,
    required this.inset,
    required this.textDrop,
  });

  final double height;
  final double radius;
  final Color fill;
  final double text;
  final double inset;
  final double textDrop;
}

/// The notes over a player, the newest lowest; they stay whether the controls show or not. Only a note with an action
/// takes touches.
class PlayerNotesView extends StatelessWidget {
  /// 274's at the bottom left: [place] from the view's edges, or full screen's, [PlayerNotesTheme.left] in from the safe
  /// area and [PlayerNotesTheme.bottom] up from the screen's bottom.
  const PlayerNotesView({super.key, required this.notes, this.place}) : session = null, floor = 0;

  /// [session]'s, as 307 draws them: centred [CentredNoteTheme.overVideo] above the bottom of the picture its player
  /// draws in the view, and never lower than [floor] above the view's bottom.
  PlayerNotesView.overVideo({super.key, required PlayerSession this.session, this.floor = 0})
    : notes = session.notes,
      place = null;

  final PlayerNotes notes;
  final EdgeInsets? place;
  final PlayerSession? session;
  final double floor;

  @override
  Widget build(BuildContext context) {
    final session = this.session;
    if (session == null) return _placed(place ?? _fullScreen(context), NoteLook.corner);
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = constraints.biggest;
        final shape = session.videoShape;
        final video = shape == null ? null : Size(shape.width.toDouble(), shape.height.toDouble());
        final over = box.height - pictureBottom(box, fit: session.fit, video: video) + CentredNoteTheme.overVideo;
        final place = EdgeInsets.only(
          left: CentredNoteTheme.sideRoom,
          right: CentredNoteTheme.sideRoom,
          bottom: math.max(over, floor),
        );
        return _placed(place, NoteLook.centred);
      },
    );
  }

  static EdgeInsets _fullScreen(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    return EdgeInsets.only(
      left: insets.left + PlayerNotesTheme.left,
      right: insets.right,
      bottom: PlayerNotesTheme.bottom,
    );
  }

  Widget _placed(EdgeInsets place, NoteLook look) => Stack(
    children: [
      Positioned(
        left: place.left,
        right: place.right,
        bottom: place.bottom,
        child: PlayerNoteColumn(notes: notes, look: look),
      ),
    ],
  );
}

/// The bottom of the picture a player draws in [box] for [fit] and the [video]'s shape, from the box's top; before the
/// shape is known, [unknown]'s, or the box's own.
double pictureBottom(Size box, {required FitMode fit, Size? video, Rect? unknown}) {
  final picture = videoPicture(box, fit: fit, video: video) ?? unknown ?? Offset.zero & box;
  return math.min(picture.bottom, box.height);
}

/// [notes] in their boxes, the oldest on top, for a layout that places them. A note with an action is one button:
/// pressed anywhere it goes and its action runs. The rest take no touches, so they reach the player under them.
class PlayerNoteColumn extends StatelessWidget {
  const PlayerNoteColumn({super.key, required this.notes, this.look = NoteLook.corner});

  final PlayerNotes notes;
  final NoteLook look;

  void _press(PlayerNote note, NoteAction action) {
    // A second press can land before the frame that takes the note away.
    if (!notes.shown.any((shown) => shown.id == note.id)) return;
    notes.remove(note.id);
    action.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    // Outside the chrome's DefaultTextStyle, so nothing ambient may leak in.
    final style = fullScreenText.merge(
      TextStyle(fontSize: look.text, fontWeight: FontWeight.normal, letterSpacing: 0, height: 1),
    );
    return ListenableBuilder(
      listenable: notes,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: look == NoteLook.corner ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        spacing: PlayerNotesTheme.gap,
        children: [
          for (final note in notes.shown)
            _NoteBox(
              key: ValueKey('player-note-${note.id}'),
              note: note,
              look: look,
              style: style,
              onPressed: switch (note.action) {
                final action? => () => _press(note, action),
                null => null,
              },
            ),
        ],
      ),
    );
  }
}

class _NoteBox extends StatelessWidget {
  const _NoteBox({super.key, required this.note, required this.look, required this.style, this.onPressed});

  final PlayerNote note;
  final NoteLook look;
  final TextStyle style;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final strut = fullScreenStrut(style);
    Widget words = Text.rich(
      latinSpacedFromChinese(note.text),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: style,
      strutStyle: strut,
    );
    final action = note.action;
    if (action != null) {
      // The words give way to the pink word when the note runs long.
      words = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(child: words),
          const SizedBox(width: SponsorTheme.noteActionGap),
          Text(
            action.label,
            maxLines: 1,
            softWrap: false,
            style: style.copyWith(color: SponsorTheme.noteAction),
            strutStyle: strut,
          ),
        ],
      );
    }
    final box = DecoratedBox(
      decoration: BoxDecoration(color: look.fill, borderRadius: BorderRadius.circular(look.radius)),
      child: SizedBox(
        height: look.height,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: look.inset),
          child: Center(
            widthFactor: 1,
            child: Transform.translate(offset: Offset(0, look.textDrop), child: words),
          ),
        ),
      ),
    );
    final onPressed = this.onPressed;
    if (action == null || onPressed == null) return IgnorePointer(child: box);
    // excludeSemantics drops the detector's own tap action, so the node carries it (ChromeTap's pattern).
    return Semantics(
      button: true,
      label: '${note.text} ${action.label}',
      onTap: onPressed,
      excludeSemantics: true,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onPressed, child: box),
    );
  }
}
