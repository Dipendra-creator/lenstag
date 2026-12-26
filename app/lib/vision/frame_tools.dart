import 'dart:typed_data';

/// A camera picture as an iPhone gives it: BGRA, four bytes a pixel.
class FrameBuffer {
  const FrameBuffer(this.width, this.height, this.bytes, this.bytesPerRow);
  final int width;
  final int height;
  final Uint8List bytes;
  final int bytesPerRow;

  /// Red, green and blue at ([x], [y]), kept inside the picture.
  (int, int, int) pixel(int x, int y) {
    final i = y.clamp(0, height - 1) * bytesPerRow + x.clamp(0, width - 1) * 4;
    return (bytes[i + 2], bytes[i + 1], bytes[i]);
  }
}
