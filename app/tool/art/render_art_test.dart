// Draws the app's backdrop, emblem and wordmark into PNGs in assets/ui/.
// The app shows these pictures instead of drawing the effects live, which is
// lighter on phones and avoids a graphics crash seen on Android emulators.
// All of it is our own art: a made-up terrain map, a grid and a hex crest.
//
// Run from app/:  flutter test tool/art/render_art_test.dart --update-goldens

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const amber = Color(0xFFFFB21E);
const ink = Color(0xFF0A0D0C);
const olive = Color(0xFF7E8F4E);

Future<void> loadFonts() async {
  final teko = FontLoader('Teko')
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Teko-Variable.ttf').readAsBytesSync())));
  await teko.load();
  final raj = FontLoader('Rajdhani')
    ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Rajdhani-Bold.ttf').readAsBytesSync())));
  await raj.load();
}

Future<void> render(WidgetTester tester, String name, Size logical, Widget child, {double ratio = 2}) async {
  tester.view.physicalSize = logical * ratio;
  tester.view.devicePixelRatio = ratio;
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: RepaintBoundary(child: SizedBox.fromSize(size: logical, child: child))),
    ),
  );
  await expectLater(find.byType(RepaintBoundary).first, matchesGoldenFile('../../assets/ui/$name.png'));
}

TextStyle teko(double size, Color color, {double weight = 600, double spacing = 0}) => TextStyle(
  fontFamily: 'Teko',
  fontSize: size,
  color: color,
  height: 1,
  letterSpacing: spacing,
  fontVariations: [FontVariation.weight(weight)],
);

void main() {
  setUpAll(loadFonts);

  testWidgets('backdrop', (tester) async {
    await render(tester, 'backdrop', const Size(960, 432), CustomPaint(painter: _TerrainPainter()));
  });

  testWidgets('mark', (tester) async {
    await render(tester, 'mark', const Size(128, 128), CustomPaint(painter: _CrestPainter()), ratio: 3);
  });

  testWidgets('wordmark', (tester) async {
    await render(
      tester,
      'wordmark',
      const Size(300, 74),
      Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: Row(
              children: [
                Text('LENS', style: teko(72, const Color(0xFFF2F2EE), spacing: 3)),
                Text('TAG', style: teko(72, amber, spacing: 3)),
              ],
            ),
          ),
        ],
      ),
      ratio: 3,
    );
  });
}

/// A made-up topographic map: wobbly contour rings round a few hills, a
/// faint grid with map references, and darker edges.
class _TerrainPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF151B18), Color(0xFF0C100F), Color(0xFF111512)],
        ).createShader(rect),
    );

    // Grid with references.
    final grid = Paint()
      ..color = const Color(0x14FFFFFF)
      ..strokeWidth = 1;
    const step = 80.0;
    for (var x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var i = 0; i * step < size.width; i++) {
      for (var j = 0; j * step < size.height; j++) {
        if ((i + j) % 3 != 0) continue;
        tp.text = TextSpan(
          text: '${String.fromCharCode(65 + i)}${j + 1}',
          style: teko(11, const Color(0x33FFFFFF), weight: 400, spacing: 1),
        );
        tp.layout();
        tp.paint(canvas, Offset(i * step + 4, j * step + 3));
      }
    }

    // Contour rings round some hills.
    final rnd = math.Random(7);
    final hills = [
      (const Offset(180, 300), 210.0),
      (const Offset(560, 120), 170.0),
      (const Offset(860, 360), 190.0),
      (const Offset(420, 420), 120.0),
    ];
    for (final (c, maxR) in hills) {
      final phases = List.generate(4, (_) => rnd.nextDouble() * math.pi * 2);
      for (var r = 14.0; r < maxR; r += 13) {
        final path = Path();
        for (var k = 0; k <= 120; k++) {
          final a = k / 120 * math.pi * 2;
          final wob = 1 +
              0.16 * math.sin(2 * a + phases[0]) +
              0.09 * math.sin(3 * a + phases[1] + r / 40) +
              0.05 * math.sin(5 * a + phases[2]);
          final p = c + Offset(math.cos(a), math.sin(a) * 0.8) * (r * wob);
          k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
        }
        final major = ((r - 14) / 13).round() % 4 == 0;
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = major ? 1.3 : 0.8
            ..color = olive.withValues(alpha: major ? 0.22 : 0.12),
        );
      }
    }

    // A faint range ring on the right.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = amber.withValues(alpha: 0.08);
    const rc = Offset(720, 230);
    for (final r in [60.0, 120.0, 180.0]) {
      canvas.drawCircle(rc, r, ring);
    }
    canvas.drawLine(rc - const Offset(200, 0), rc + const Offset(200, 0), ring);
    canvas.drawLine(rc - const Offset(0, 200), rc + const Offset(0, 200), ring);

    // Darker edges.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          radius: 0.95,
          colors: [Color(0x00000000), Color(0xC0000000)],
          stops: [0.55, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_TerrainPainter old) => false;
}

/// The LensTag crest: a hexagon with an amber edge, a reticle and a lens.
class _CrestPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 4;
    Path hex(double rad) {
      final p = Path();
      for (var i = 0; i < 6; i++) {
        final a = math.pi / 6 + i * math.pi / 3;
        final pt = c + Offset(math.cos(a), math.sin(a)) * rad;
        i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
      }
      return p..close();
    }

    canvas.drawPath(
      hex(r),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2A322E), Color(0xFF121614)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawPath(
      hex(r),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.07
        ..color = amber,
    );
    canvas.drawPath(
      hex(r * 0.84),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = amber.withValues(alpha: 0.35),
    );
    final line = Paint()
      ..color = const Color(0xFFF2F2EE)
      ..strokeWidth = r * 0.06
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.square;
    canvas.drawCircle(c, r * 0.42, line);
    for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
      canvas.drawLine(c + d * (r * 0.2), c + d * (r * 0.34), line);
      canvas.drawLine(c + d * (r * 0.5), c + d * (r * 0.66), line);
    }
    canvas.drawCircle(c, r * 0.07, Paint()..color = amber);
    // Corner ticks at the top, like a sight.
    final tick = Paint()
      ..color = amber
      ..strokeWidth = r * 0.05;
    for (final s in [-1.0, 1.0]) {
      canvas.drawLine(c + Offset(s * r * 0.18, -r * 0.78), c + Offset(s * r * 0.32, -r * 0.78), tick);
    }
  }

  @override
  bool shouldRepaint(_CrestPainter old) => false;
}
