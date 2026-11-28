import 'dart:math' as math;

import 'player_contract.dart';

/// iPad Air 4 (A14) decodes H.264 and HEVC through VideoToolbox only.
///
/// `VT` is MDK's VideoToolbox backend name, not a codec. FFmpeg/dav1d are
/// deliberately absent: 4K software decoding cannot sustain 2x playback on
/// this SoC, and a failed software fallback would turn dropped frames into a
/// stalled or terminated pipeline.
const List<String> fvpIpadVideoDecoders = ['VT'];

/// Physical pixel budget of the iPad Air 4 panel (2360x1640).
///
/// Decoding still happens at the source resolution. Only the BGRA hand-off to
/// Flutter is bounded: MDK scales into the texture while rendering, so a 4K
/// frame costs 12.5 MB per buffer instead of 33 MB and the Metal blit copies
/// 2.6x fewer pixels. The aspect ratio is preserved, therefore the Flutter
/// texture keeps the source shape.
const int ipadFvpMaxTextureLongEdge = 2360;
const int ipadFvpMaxTextureShortEdge = 1640;

/// Returns null when the source already fits the panel and no scaling is
/// needed. Even dimensions keep IOSurface rows aligned.
VideoDimensions? ipadFvpTextureSize(VideoDimensions source) {
  final width = source.width;
  final height = source.height;
  if (width <= 0 || height <= 0) return null;
  final longEdge = math.max(width, height);
  final shortEdge = math.min(width, height);
  var scale = 1.0;
  if (longEdge > ipadFvpMaxTextureLongEdge) {
    scale = ipadFvpMaxTextureLongEdge / longEdge;
  }
  if (shortEdge * scale > ipadFvpMaxTextureShortEdge) {
    scale = ipadFvpMaxTextureShortEdge / shortEdge;
  }
  if (scale >= 1) return null;
  int even(int value) {
    final rounded = (value * scale).round();
    return math.max(2, rounded.isEven ? rounded : rounded - 1);
  }

  return VideoDimensions(even(width), even(height));
}
