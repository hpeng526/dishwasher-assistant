import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'panel.dart';

class Clip {
  final List<Uint8List> frames;
  final int ms;
  const Clip(this.frames, this.ms);
  static Future<Clip> open(String path) async {
    final map = await const MethodChannel(
      'panel/frames',
    ).invokeMapMethod<String, dynamic>('sample', path);
    return Clip((map!['frames'] as List).cast<Uint8List>(), map['ms'] as int);
  }

  Future<Pixels> decode(int i) async {
    final codec = await ui.instantiateImageCodec(frames[i]);
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        return Pixels(bytes!.buffer.asUint8List(), image.width, image.height);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<Panel?> find() async {
    for (final index in [0, frames.length ~/ 2]) {
      final pixels = await decode(index);
      final panel = await compute(_locate, pixels);
      if (panel != null) return panel;
    }
    return null;
  }

  Future<List<Reading>> analyze(
    Panel panel,
    void Function(double) progress,
  ) async {
    final signals = List.generate(lamps.length, (_) => <double>[]);
    for (int i = 0; i < frames.length; i++) {
      final sample = (await decode(i)).read(panel);
      for (int j = 0; j < lamps.length; j++) {
        signals[j].add(sample[j]);
      }
      progress((i + 1) / frames.length);
    }
    return signals.map(classify).toList();
  }
}

Panel? _locate(Pixels p) => p.locate();
