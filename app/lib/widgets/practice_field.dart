import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../local/practice.dart';
import '../main.dart';
import 'tac.dart';

/// Which way the phone points, in degrees: yaw (left/right, 0 = where it
/// pointed when practice began) and pitch (up/down). Follows the gyroscope,
/// and dragging a finger on the screen turns it too, for phones without one.
class LookTracker extends ChangeNotifier {
  double yaw = 0;
  double pitch = 0;
  final _subs = <StreamSubscription<Object?>>[];
  DateTime? _last;
  double _upSign = 1;

  void start() {
    try {
      // Which long edge is up: the gyroscope turns the other way when the
      // phone is held sideways the other way round.
      _subs.add(
        accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
          if (e.x.abs() > 3) _upSign = e.x >= 0 ? 1 : -1;
        }, onError: (_) {}),
      );
      _subs.add(
        gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval).listen((e) {
          final now = e.timestamp;
          final last = _last;
          _last = now;
          if (last == null) return;
          final dt = now.difference(last).inMicroseconds / 1e6;
          if (dt <= 0 || dt > 0.2) return;
          const toDeg = 180 / math.pi;
          // Held sideways: turning right spins the phone about its long axis
          // (x), tilting up about its short axis (y).
          yaw += -e.x * _upSign * dt * toDeg;
          pitch += -e.y * _upSign * dt * toDeg;
          pitch = pitch.clamp(-45.0, 45.0);
          notifyListeners();
        }, onError: (_) {}),
      );
    } catch (_) {
      // No sensors (or a test): dragging still works.
    }
  }

  void drag(Offset delta, double pxPerDeg) {
    yaw -= delta.dx / pxPerDeg;
    pitch = (pitch + delta.dy / pxPerDeg).clamp(-45.0, 45.0);
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

/// How wide the back camera sees, held sideways, in degrees.
const fieldOfView = 64.0;

/// A bot as it appears on screen.
class BotOnScreen {
  const BotOnScreen({required this.bot, required this.centre, required this.height, required this.distance});
  final PracticeBot bot;

  /// Middle of the chest, in screen pixels.
  final Offset centre;

  /// Head to feet, in pixels.
  final double height;
  final double distance;

  Rect get body =>
      Rect.fromCenter(center: centre + Offset(0, height * 0.06), width: height * 0.34, height: height * 0.56);
  Offset get headCentre => centre - Offset(0, height * 0.34);
  double get headRadius => height * 0.095;
  Rect get legs => Rect.fromLTRB(
    centre.dx - height * 0.15,
    centre.dy + height * 0.32,
    centre.dx + height * 0.15,
    centre.dy + height * 0.62,
  );
}

double _wrap(double deg) => ((deg + 180) % 360 + 360) % 360 - 180;

/// Where each bot is on a screen of [size], looking at ([yaw], [pitch]) with
/// [zoom]. Bots behind you get null.
List<BotOnScreen?> placeBots(
  List<PracticeBot> bots, {
  required double t,
  required double pace,
  required double yaw,
  required double pitch,
  required Size size,
  double zoom = 1,
}) {
  final pxPerDeg = size.width / fieldOfView * zoom;
  return [
    for (final b in bots)
      () {
        final dx = _wrap(b.yaw(t, pace) - yaw);
        if (dx.abs() > 100) return null;
        final dy = b.pitch(t, pace) - pitch;
        final d = b.distance(t, pace);
        final tall = 2 * math.atan(0.9 / d) * 180 / math.pi * pxPerDeg;
        return BotOnScreen(
          bot: b,
          centre: Offset(size.width / 2 + dx * pxPerDeg, size.height / 2 - dy * pxPerDeg),
          height: tall,
          distance: d,
        );
      }(),
  ];
}

/// The bot under the screen's centre, nearest first, and whether it is the head.
({PracticeBot bot, bool head})? botUnderCrosshair(List<BotOnScreen?> placed, Size size, {Set<String> skip = const {}}) {
  final c = size.center(Offset.zero);
  final sorted = [for (final p in placed) ?p]..sort((a, b) => a.distance.compareTo(b.distance));
  for (final p in sorted) {
    if (skip.contains(p.bot.id)) continue;
    if ((c - p.headCentre).distance <= p.headRadius * 1.15) return (bot: p.bot, head: true);
    if (p.body.inflate(p.height * 0.02).contains(c) || p.legs.contains(c)) return (bot: p.bot, head: false);
  }
  return null;
}

/// Draws the bots over the camera picture, with arrows at the edges for bots
/// off to the side.
class PracticeField extends StatefulWidget {
  const PracticeField({
    super.key,
    required this.session,
    required this.look,
    required this.zoom,
    required this.frozenIds,
    required this.shields,
    required this.shieldMax,
  });
  final PracticeSession session;
  final LookTracker look;
  final double zoom;
  final Set<String> frozenIds;
  final Map<String, int> shields;
  final int shieldMax;

  @override
  State<PracticeField> createState() => _PracticeFieldState();
}

class _PracticeFieldState extends State<PracticeField> with SingleTickerProviderStateMixin {
  // Bots keep moving, so redraw every frame.
  late final Ticker _ticker = createTicker((_) => setState(() {}))..start();

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final w = widget;
        final placed = placeBots(
          w.session.bots,
          t: w.session.t,
          pace: w.session.difficulty.pace,
          yaw: w.look.yaw,
          pitch: w.look.pitch,
          size: size,
          zoom: w.zoom,
        );
        final aimed = botUnderCrosshair(placed, size, skip: w.frozenIds);
        return CustomPaint(
          size: size,
          painter: _FieldPainter(
            placed: placed,
            aimedId: aimed?.bot.id,
            frozenIds: w.frozenIds,
            shields: w.shields,
            shieldMax: w.shieldMax,
          ),
        );
      },
    );
  }
}

class _FieldPainter extends CustomPainter {
  _FieldPainter({
    required this.placed,
    required this.aimedId,
    required this.frozenIds,
    required this.shields,
    required this.shieldMax,
  });
  final List<BotOnScreen?> placed;
  final String? aimedId;
  final Set<String> frozenIds;
  final Map<String, int> shields;
  final int shieldMax;

  @override
  void paint(Canvas canvas, Size size) {
    // Far ones first, so near ones stand in front.
    final order = [for (final p in placed) ?p]..sort((a, b) => b.distance.compareTo(a.distance));
    for (final p in order) {
      final onScreen = p.centre.dx > -p.height && p.centre.dx < size.width + p.height;
      if (onScreen) {
        _drawBot(canvas, p);
      } else {
        _drawArrow(canvas, size, p);
      }
    }
  }

  void _drawBot(Canvas canvas, BotOnScreen p) {
    final frozen = frozenIds.contains(p.bot.id);
    final aimed = p.bot.id == aimedId;
    final h = p.height;
    final edge = frozen ? const Color(0xFF9FE8FF) : (aimed ? tacAmber : teamBlue);
    final fill = Paint()
      ..color = (frozen ? const Color(0xFF6FA8C0) : const Color(0xFF2B3236)).withValues(alpha: frozen ? 0.55 : 0.92);
    final line = Paint()
      ..color = edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, h * 0.012);

    // A training dummy: legs, body with chest plate, head with a visor.
    final legs = p.legs;
    final legW = legs.width * 0.42;
    for (final lx in [legs.left, legs.right - legW]) {
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(lx, legs.top, legW, legs.height), Radius.circular(legW * 0.3));
      canvas.drawRRect(r, fill);
      canvas.drawRRect(r, line);
    }
    final body = RRect.fromRectAndRadius(p.body, Radius.circular(h * 0.05));
    canvas.drawRRect(body, fill);
    canvas.drawRRect(body, line);
    // Chest plate in team colour.
    final plate = Rect.fromCenter(
      center: p.body.center - Offset(0, h * 0.06),
      width: p.body.width * 0.6,
      height: p.body.height * 0.34,
    );
    canvas.drawRect(plate, Paint()..color = edge.withValues(alpha: frozen ? 0.3 : 0.55));
    canvas.drawCircle(p.headCentre, p.headRadius, fill);
    canvas.drawCircle(p.headCentre, p.headRadius, line);
    canvas.drawRect(
      Rect.fromCenter(
        center: p.headCentre + Offset(0, p.headRadius * 0.05),
        width: p.headRadius * 1.3,
        height: p.headRadius * 0.4,
      ),
      Paint()..color = edge,
    );

    // Name, distance and shield above the head.
    final top = p.headCentre.dy - p.headRadius - 8;
    final label = TextPainter(
      text: TextSpan(
        text: '${p.bot.name.toUpperCase()}  ${p.distance.round()}M',
        style: tekoStyle(15, color: frozen ? const Color(0xFF9FE8FF) : tacText, spacing: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, Offset(p.centre.dx - label.width / 2, top - 22));
    final barW = math.max(36.0, h * 0.3);
    final share = ((shields[p.bot.id] ?? shieldMax) / shieldMax).clamp(0.0, 1.0);
    final bar = Rect.fromLTWH(p.centre.dx - barW / 2, top - 6, barW, 4);
    canvas.drawRect(bar, Paint()..color = Colors.black54);
    canvas.drawRect(
      Rect.fromLTWH(bar.left, bar.top, barW * share, 4),
      Paint()..color = frozen ? const Color(0xFF9FE8FF) : teamBlue,
    );
    if (frozen) {
      final f = TextPainter(
        text: TextSpan(
          text: 'FROZEN',
          style: tekoStyle(math.max(16, h * 0.08), color: const Color(0xFFDFF7FF), spacing: 2),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      f.paint(canvas, p.centre - Offset(f.width / 2, f.height / 2));
    }
  }

  void _drawArrow(Canvas canvas, Size size, BotOnScreen p) {
    if (frozenIds.contains(p.bot.id)) return;
    // Above the gun slots and the ammo count, level with the shield.
    final right = p.centre.dx > size.width / 2;
    final y = size.height * 0.3;
    final x = right ? size.width - 170 : 170.0;
    final s = right ? 1.0 : -1.0;
    final path = Path()
      ..moveTo(x + 14 * s, y)
      ..lineTo(x - 8 * s, y - 16)
      ..lineTo(x - 8 * s, y + 16)
      ..close();
    canvas.drawPath(path, Paint()..color = teamBlue.withValues(alpha: 0.9));
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black54
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_FieldPainter old) => true;
}
