import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:lenstag/vision/camera_feed.dart';
import 'package:lenstag/vision/people.dart';

typedef Rgb = (int, int, int);
const wall = (225, 225, 220), black = (20, 18, 18), skin = (180, 130, 100);
const whiteShirt = (235, 235, 235), redShirt = (200, 30, 35), blueShirt = (35, 60, 190), jeans = (50, 65, 110);
const blonde = (215, 185, 110), khaki = (190, 165, 120), green = (40, 150, 60);

/// A standing person drawn in the tiny picture: a head, a body with arms, and
/// two legs with wall between them. The box fits them tightly.
SeenPerson person({
  double x = 0.5,
  double top = 0.2,
  double height = 0.6,
  Rgb shirt = redShirt,
  Rgb hair = black,
  Rgb legs = jeans,
  bool masked = true,
  double score = 0.8,
  double light = 1,
}) {
  const aspect = 16 / 9;
  final w = height * 0.36 / aspect;
  final box = Box(x - w / 2, top, x + w / 2, top + height);
  final crop = Box(box.left - w * .12, box.top - height * .12, box.right + w * .12, box.bottom + height * .12);
  final t = Uint8List(thumbW * thumbH * 4);
  for (var j = 0; j < thumbH; j++) {
    final v = (crop.top + (j + .5) / thumbH * crop.height - box.top) / height;
    for (var i = 0; i < thumbW; i++) {
      final u = (crop.left + (i + .5) / thumbW * crop.width - x) / (w / 2); // -1 to 1
      var c = wall;
      var body = false;
      if (v >= 0 && v < .15 && u.abs() < .35) (c, body) = (v < .06 ? hair : skin, true);
      if (v >= .16 && v < .5 && u.abs() < .95) (c, body) = (shirt, true);
      if (v >= .5 && v <= 1 && u.abs() > .15 && u.abs() < .6) (c, body) = (legs, true);
      final k = (j * thumbW + i) * 4;
      t[k] = (c.$1 * light).round().clamp(0, 255);
      t[k + 1] = (c.$2 * light).round().clamp(0, 255);
      t[k + 2] = (c.$3 * light).round().clamp(0, 255);
      t[k + 3] = body ? 255 : 0;
    }
  }
  return SeenPerson(box: box, crop: crop, score: score, aspect: aspect, thumb: t, masked: masked);
}

/// A camera that sees what a test tells it to.
class FakeFeed extends CameraFeed {
  bool open_ = false;
  void see(List<SeenPerson> people) =>
      onPeople?.call(PeopleFrame(takenAt: DateTime.now(), people: people, closeUp: false));

  @override
  Widget? get picture => const SizedBox(width: 1280, height: 720);
  @override
  double get aspect => 16 / 9;
  @override
  bool get stopped => false;
  @override
  Future<void> open({required bool front, required bool detect}) async => open_ = true;
  @override
  Future<void> close() async => open_ = false;
  @override
  Future<double> zoom(double wanted) async => wanted;
  @override
  Future<void> restart() async {}
  @override
  Future<String> log() async => '';
}
