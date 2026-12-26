import 'package:material_ui/material_ui.dart';

import '../vision/people.dart';
import '../vision/target_scanner.dart';
import '../vision/tracker.dart';
import 'camera_fill.dart';
import 'tac.dart';

/// How to mark a person: a name if we know who they are, and a colour.
typedef PersonMark = ({String? name, Color color, bool locked});

/// Corner brackets around every person the camera sees, with the player's
/// name once they are recognised, so you can tell whom a shot would count on.
class PeopleMarks extends StatelessWidget {
  const PeopleMarks({super.key, required this.scanner, required this.nameOf, this.mirrored = false});
  final TargetScanner scanner;
  final PersonMark Function(Track) nameOf;
  final bool mirrored;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _MarksPainter(
      [
        for (final t in scanner.tracker.tracks)
          if (t.sightings >= 2) (box: t.box, searched: t.person.aspect, mark: nameOf(t)),
      ],
      scanner.feed.aspect,
      mirrored,
    ),
  );
}

class _MarksPainter extends CustomPainter {
  _MarksPainter(this.people, this.aspect, this.mirrored);
  final List<({Box box, double searched, PersonMark mark})> people;
  final double aspect;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in people) {
      final r = onScreen(p.box, size, aspect, searched: p.searched, mirrored: mirrored);
      final len = (r.shortestSide * 0.22).clamp(8.0, 34.0);
      final path = Path();
      for (final (x, y, dx, dy) in [
        (r.left, r.top, 1, 1),
        (r.right, r.top, -1, 1),
        (r.left, r.bottom, 1, -1),
        (r.right, r.bottom, -1, -1),
      ]) {
        path
          ..moveTo(x + dx * len, y)
          ..lineTo(x, y)
          ..lineTo(x, y + dy * len);
      }
      for (final (color, width) in [
        (Colors.black45, p.mark.locked ? 6.0 : 4.0),
        (p.mark.color, p.mark.locked ? 3.0 : 1.5),
      ]) {
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = width,
        );
      }
      final name = p.mark.name;
      if (name == null) continue;
      final text = TextPainter(
        text: TextSpan(
          text: name.toUpperCase(),
          style: tekoStyle(18, color: p.mark.color, spacing: 1),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '...',
      )..layout(maxWidth: 160);
      text.paint(
        canvas,
        Offset(
          (r.center.dx - text.width / 2).clamp(0, size.width - text.width),
          (r.top - text.height).clamp(0, size.height - text.height),
        ),
      );
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(_MarksPainter old) => true;
}
