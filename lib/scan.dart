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

  Future<({Panel panel, int index})?> find() async {
    final options = <Candidate>[];
    // Use uneven intervals so periodic blinking is less likely to put all
    // sampled frames in the dark part of the cycle.
    for (final fraction in [0.0, .26, .63]) {
      final index = (frames.length * fraction).floor();
      final choices = await compute(_locate, await decode(index));
      for (final choice in choices) {
        options.add((panel: choice.panel, score: choice.score, index: index));
      }
    }
    return chooseAnchor(options);
  }

  // Follow the same physical controls in both directions from a good frame.
  // Never splice two shots together into a single blinking signal.
  Future<ScanResult> analyze(
    Panel panel,
    int anchor,
    void Function(double) progress, {
    bool manual = false,
  }) async {
    final positions = List<Panel?>.filled(frames.length, null);
    final samples = List<List<double>?>.filled(frames.length, null);
    final reference = await decode(anchor);
    final fixed = manual && (await compute(_track, (reference, panel))) == null;
    positions[anchor] = panel;
    samples[anchor] = reference.read(panel);
    int processed = 1;
    for (final direction in [1, -1]) {
      var last = panel;
      int missed = 0;
      for (
        int i = anchor + direction;
        i >= 0 && i < frames.length;
        i += direction
      ) {
        final pixels = await decode(i);
        final next = fixed ? panel : await compute(_track, (pixels, last));
        progress(++processed / frames.length);
        if (next == null) {
          if (++missed >= 2) break;
          continue;
        }
        missed = 0;
        last = next;
        positions[i] = next;
        samples[i] = pixels.read(next);
      }
    }
    final usable = samples.nonNulls.toList();
    if (usable.length < 10) {
      throw const FormatException('连续可用画面不足，请换一帧重新定位，或稳定拍摄 5–10 秒。');
    }
    final lights = List.generate(
      lamps.length,
      (j) => classify(usable.map((s) => s[j]).toList()),
    );
    return ScanResult(lights, positions, fixed);
  }
}

class ScanResult {
  final List<Reading> readings;
  final List<Panel?> positions;
  final bool fixed;
  const ScanResult(this.readings, this.positions, this.fixed);
  int get count => positions.nonNulls.length;
}

List<({Panel panel, double score})> _locate(Pixels p) => p.candidates();

typedef Candidate = ({Panel panel, double score, int index});

({Panel panel, int index})? chooseAnchor(List<Candidate> options) {
  Candidate? best;
  double bestScore = 0;
  for (final option in options) {
    if (option.score < 145) continue;
    final p = option.panel;
    double score = option.score;
    // Support must come from other frames with a similar location, scale
    // and orientation. Never average coordinates across a moving shot.
    for (final other in options) {
      final q = other.panel;
      if (option.index == other.index || p.turns != q.turns) continue;
      if ((p.length - q.length).abs() < p.length * .2 &&
          (p.x - q.x).abs() < p.length * .35 &&
          (p.y - q.y).abs() < p.length * .35) {
        score += other.score * .25;
      }
    }
    if (score > bestScore) {
      bestScore = score;
      best = option;
    }
  }
  return best == null ? null : (panel: best.panel, index: best.index);
}

Panel? _track((Pixels, Panel) task) {
  final (p, last) = task;
  final candidate = p.locate(last.turns, near: last);
  if (candidate == null || candidate.score < 60) return null;
  return candidate.panel;
}
