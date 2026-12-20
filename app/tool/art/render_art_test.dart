// Draws the app's backdrop, logo and wordmark into PNGs in assets/ui/.
// The app shows these pictures instead of drawing the effects live, which is
// lighter on phones and avoids a graphics crash seen on Android emulators.
//
// Run from app/:  flutter test tool/art/render_art_test.dart --update-goldens

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const neonCyan = Color(0xFF22E4FF);
const neonPink = Color(0xFFFF3D9A);
const inkDeep = Color(0xFF060914);
const inkMid = Color(0xFF0C1230);
const neonViolet = Color(0xFF8B5CFF);

Future<void> loadFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT'] ?? '/home/claude/sdk/flutter'}/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final f in ['Regular', 'Bold', 'Black']) {
    roboto.addFont(Future.value(ByteData.sublistView(File('$dir/Roboto-$f.ttf').readAsBytesSync())));
  }
  await roboto.load();
}

Future<void> render(WidgetTester tester, String name, Size logical, Widget child, {double ratio = 2}) async {
  tester.view.physicalSize = logical * ratio;
  tester.view.devicePixelRatio = ratio;
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          child: SizedBox.fromSize(size: logical, child: child),
        ),
      ),
    ),
  );
  await expectLater(find.byType(RepaintBoundary).first, matchesGoldenFile('../../assets/ui/$name.png'));
}

void main() {
  testWidgets('backdrop', (tester) async {
    await render(tester, 'backdrop', const Size(960, 432), CustomPaint(painter: _BackdropPainter(0.12)));
  });
  testWidgets('mark', (tester) async {
    await render(tester, 'mark', const Size(128, 128), CustomPaint(painter: _MarkPainter(0.08)), ratio: 3);
  });
  testWidgets('wordmark', (tester) async {
    await loadFonts();
    const style = TextStyle(
      fontFamily: 'Roboto',
      fontSize: 60,
      fontWeight: FontWeight.w900,
      letterSpacing: 3.6,
      height: 1,
    );
    await render(
      tester,
      'wordmark',
      const Size(300, 64),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('LENS', style: style.copyWith(color: const Color(0xFFFFFFFF))),
          ShaderMask(
            shaderCallback: (b) => const LinearGradient(colors: [neonCyan, neonPink]).createShader(b),
            child: Text('TAG', style: style.copyWith(color: const Color(0xFFFFFFFF))),
          ),
        ],
      ),
      ratio: 3,
    );
  });
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [inkDeep, inkMid, inkDeep],
        ).createShader(rect),
    );
    final a = t * 2 * math.pi;
    void glow(Offset c, double r, Color color) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    final s = size.shortestSide;
    glow(
      Offset(size.width * (0.18 + 0.05 * math.cos(a)), size.height * (0.2 + 0.06 * math.sin(a))),
      s * 0.75,
      neonCyan.withValues(alpha: 0.16),
    );
    glow(
      Offset(size.width * (0.85 + 0.04 * math.sin(a)), size.height * (0.85 + 0.05 * math.cos(a))),
      s * 0.8,
      neonPink.withValues(alpha: 0.14),
    );
    glow(
      Offset(size.width * 0.55, size.height * (0.05 + 0.04 * math.sin(a * 2))),
      s * 0.5,
      neonViolet.withValues(alpha: 0.10),
    );

    // A faint grid, fading towards the top.
    final grid = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [Colors.white.withValues(alpha: 0.06), Colors.white.withValues(alpha: 0)],
      ).createShader(rect)
      ..strokeWidth = 1;
    const gap = 36.0;
    final shift = (t * gap * 4) % gap;
    for (var x = -gap + shift; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = shift; y < size.height; y += gap) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.t != t;
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final sweep = SweepGradient(
      colors: const [neonCyan, neonViolet, neonPink, neonCyan],
      transform: GradientRotation(t * 2 * math.pi),
    ).createShader(Rect.fromCircle(center: c, radius: r));

    // Soft glow behind.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: [neonCyan.withValues(alpha: 0.25), neonCyan.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Outer ring in segments, turning.
    final outer = Paint()
      ..shader = sweep
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.07
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final start = t * 2 * math.pi + i * math.pi / 2 + 0.18;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.86), start, math.pi / 2 - 0.36, false, outer);
    }

    // Inner lens.
    canvas.drawCircle(
      c,
      r * 0.52,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.05
        ..color = Colors.white.withValues(alpha: 0.9),
    );
    canvas.drawCircle(
      c,
      r * 0.36,
      Paint()
        ..shader = const RadialGradient(colors: [Color(0xFF2A3A7A), inkDeep])
            .createShader(Rect.fromCircle(center: c, radius: r * 0.36)),
    );

    // Crosshair ticks.
    final tick = Paint()
      ..color = neonCyan
      ..strokeWidth = r * 0.06
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final ang = i * math.pi / 2;
      final d = Offset(math.cos(ang), math.sin(ang));
      canvas.drawLine(c + d * (r * 0.62), c + d * (r * 0.74), tick);
    }

    // Pulsing centre dot.
    final pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi * 3);
    canvas.drawCircle(c, r * (0.08 + 0.03 * pulse), Paint()..color = neonPink);
    canvas.drawCircle(c, r * (0.16 + 0.06 * pulse), Paint()..color = neonPink.withValues(alpha: 0.25 * (1 - pulse)));
    // Lens glint.
    canvas.drawCircle(c + Offset(-r * 0.14, -r * 0.14), r * 0.06, Paint()..color = Colors.white.withValues(alpha: 0.7));
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.t != t;
}
