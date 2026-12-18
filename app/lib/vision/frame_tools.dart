import 'dart:typed_data';

/// A camera frame in one buffer the pose model accepts: NV21 on Android,
/// BGRA on iPhone.
class FrameBuffer {
  FrameBuffer.nv21(this.width, this.height, this.bytes)
      : bytesPerRow = width,
        isNv21 = true;
  FrameBuffer.bgra(this.width, this.height, this.bytes, this.bytesPerRow) : isNv21 = false;

  final int width;
  final int height;
  final Uint8List bytes;
  final int bytesPerRow;
  final bool isNv21;

  /// Average RGB of a square patch of side [size] at the frame's centre.
  (int, int, int) sampleCenter({int size = 16}) => sampleAt(width ~/ 2, height ~/ 2, size: size);

  /// Average RGB of a square patch of side [size] centred on ([cx], [cy]).
  /// Parts of the patch outside the frame are skipped.
  (int, int, int) sampleAt(int cx, int cy, {int size = 16}) {
    final half = size ~/ 2;
    final step = size > 24 ? 3 : 2;
    var r = 0, g = 0, b = 0, n = 0;
    for (var y = cy - half; y < cy + half; y += step) {
      for (var x = cx - half; x < cx + half; x += step) {
        if (x < 0 || y < 0 || x >= width || y >= height) continue;
        final (pr, pg, pb) = isNv21 ? _nv21Pixel(x, y) : _bgraPixel(x, y);
        r += pr;
        g += pg;
        b += pb;
        n++;
      }
    }
    if (n == 0) return (0, 0, 0);
    return (r ~/ n, g ~/ n, b ~/ n);
  }

  (int, int, int) _bgraPixel(int x, int y) {
    final i = y * bytesPerRow + x * 4;
    return (bytes[i + 2], bytes[i + 1], bytes[i]);
  }

  (int, int, int) _nv21Pixel(int x, int y) {
    final yy = bytes[y * width + x];
    final uvIndex = width * height + (y >> 1) * width + (x & ~1);
    final v = bytes[uvIndex] - 128;
    final u = bytes[uvIndex + 1] - 128;
    return yuvToRgb(yy, u, v);
  }
}

/// BT.601 YUV to RGB, with U and V already centred on 0.
(int, int, int) yuvToRgb(int y, int u, int v) {
  int c(double f) => f.round().clamp(0, 255);
  return (
    c(y + 1.402 * v),
    c(y - 0.344136 * u - 0.714136 * v),
    c(y + 1.772 * u),
  );
}

/// One plane of a YUV_420_888 camera frame.
class YuvPlane {
  const YuvPlane(this.bytes, this.rowStride, [this.pixelStride = 1]);
  final Uint8List bytes;
  final int rowStride;
  final int pixelStride;
}

/// Packs a 3-plane YUV_420_888 frame (what Android's CameraX streams) into a
/// single NV21 buffer (Y rows, then interleaved V,U), which ML Kit accepts.
Uint8List yuv420ToNv21(int width, int height, YuvPlane yPlane, YuvPlane uPlane, YuvPlane vPlane) {
  final out = Uint8List(width * height + 2 * ((width + 1) ~/ 2) * ((height + 1) ~/ 2));
  var o = 0;
  for (var row = 0; row < height; row++) {
    final start = row * yPlane.rowStride;
    out.setRange(o, o + width, yPlane.bytes, start);
    o += width;
  }
  final cw = (width + 1) ~/ 2, ch = (height + 1) ~/ 2;
  for (var row = 0; row < ch; row++) {
    for (var col = 0; col < cw; col++) {
      final vi = row * vPlane.rowStride + col * vPlane.pixelStride;
      final ui = row * uPlane.rowStride + col * uPlane.pixelStride;
      out[o++] = vPlane.bytes[vi];
      out[o++] = uPlane.bytes[ui];
    }
  }
  return out;
}
