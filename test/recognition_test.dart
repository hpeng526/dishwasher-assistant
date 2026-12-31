import 'dart:typed_data';
import 'package:dishwasher_assistant/panel.dart';
import 'package:dishwasher_assistant/scan.dart';
import 'package:flutter_test/flutter_test.dart';

// Draw synthetic controls and LEDs directly in device coordinates.
// No customer images are used in CI.
Pixels synthetic(int turns, {int shift = 0, int red = 252, int green = 120}) {
  final width = turns.isOdd ? 180 : 720, height = turns.isOdd ? 720 : 180;
  final image = Uint8List(width * height * 4)
    ..fillRange(0, width * height * 4, 155);
  final panel = Panel(
    125 + shift.toDouble(),
    68,
    410,
    3,
  ).rotated(turns, 720, 180);
  void mark(int cx, int cy, int rx, int ry, int r, int g) {
    for (int x = cx - rx; x <= cx + rx; x++) {
      for (int y = cy - ry; y <= cy + ry; y++) {
        final (u, v) = panel.at(x, y);
        final k = (v.round() * width + u.round()) * 4;
        image[k] = r;
        image[k + 1] = g;
        image[k + 2] = g;
        image[k + 3] = 255;
      }
    }
  }

  for (final x in [0, 90, 570, 660]) {
    for (int i = -11; i <= 11; i += 5) {
      mark(x + i, 0, 1, 11, 25, 25);
      mark(x + i, 26, 1, 6, 25, 25);
    }
  }
  for (final i in [5, 9, 10, 11]) {
    final (_, x, y, _) = lamps[i];
    mark(x, y, 9, 5, red, green);
  }
  return Pixels(image, width, height);
}

void main() {
  test('首帧字幕分数更高时优先采用多帧一致的面板', () {
    const caption = Panel(210, 510, 180, 0);
    const panel = Panel(125, 68, 410, 3);
    const moved = Panel(145, 69, 410, 3);
    final pick = chooseAnchor([
      (panel: caption, score: 240.0, index: 0),
      (panel: panel, score: 196.0, index: 0),
      (panel: moved, score: 216.0, index: 7),
      (panel: panel, score: 190.0, index: 18),
    ]);
    expect(pick, (panel: moved, index: 7));
    expect(chooseAnchor([(panel: caption, score: 140.0, index: 0)]), isNull);
  });
  test('压缩后较暗的红灯仍能区分闪烁和灰色反光', () {
    const panel = Panel(125, 68, 410, 3);
    final on = synthetic(0, red: 184, green: 160).read(panel);
    final off = synthetic(0, red: 155, green: 155).read(panel);
    final gray = synthetic(0, red: 200, green: 200).read(panel);
    for (final i in [5, 9, 10, 11]) {
      Reading cycle(double v) =>
          classify(List.generate(24, (j) => j % 6 < 3 ? v : off[i]));
      expect(cycle(on[i]).light, Light.blink);
      expect(cycle(gray[i]).light, Light.off);
    }
  });
  test('亮灯冲突时列出灯名和状态，不直接推断故障', () {
    final lights = List.generate(
      lamps.length,
      (i) => classify(List.filled(20, [9, 10].contains(i) ? 90.0 : 0.0)),
    );
    final result = diagnose(lights);
    expect(result.title, '无法确认当前程序');
    expect(result.notes.join(), contains('智洗常亮、强洗常亮'));
    expect(result.notes.join(), contains('重新定位'));
  });
  test('旋转、平移后跟踪灯位，切到空白时不继续读灯', () {
    for (int t = 0; t < 4; t++) {
      final first = synthetic(t);
      final p =
          first.candidates().reduce((a, b) => a.score > b.score ? a : b).panel;
      expect(p.turns, (4 - t) % 4);
      final moved = synthetic(t, shift: 20);
      final next = moved.locate(p.turns, near: p)!.panel;
      final data = moved.read(next);
      expect(
        [
          for (int j = 0; j < data.length; j++)
            if (data[j] > 55) j,
        ],
        [5, 9, 10, 11],
      );
      expect(
        Pixels(
          Uint8List(first.rgba.length),
          first.w,
          first.h,
        ).locate(p.turns, near: next),
        isNull,
      );
    }
  });
  test('组内任一对节奏不一致时，整组不显示同步', () {
    final lights = List.generate(lamps.length, (i) {
      final trace = List.generate(24, (k) => k % 6 < 3);
      // Each program differs from the drying lamp in only two frames,
      // but the programs disagree with each other in four frames.
      if (i == 9) trace[2] = trace[8] = false;
      if (i == 10) trace[14] = trace[20] = false;
      return (
        light: [5, 9, 10].contains(i) ? Light.blink : Light.off,
        trace: trace,
      );
    });
    final result = diagnose(lights);
    expect(result.notes.first, contains('尚未确认同步'));
    expect(result.notes.join(), isNot(contains('部分相符')));
  });
  test('未收录的四灯组合不直接判为供水或排水故障', () {
    final readings = List.generate(
      lamps.length,
      (i) => classify(
        List.generate(
          24,
          (j) => [5, 9, 10, 11].contains(i) && j % 6 < 3 ? 90.0 : 0.0,
        ),
      ),
    );
    final result = diagnose(readings);
    expect(result.title, '未收录的灯光组合');
    expect(result.notes.join(), contains('保持干燥、智洗、强洗、节能同步闪烁'));
    expect(result.notes.join(), contains('部分相符'));
    expect(
      diagnose(readings, manual: true).notes.join(),
      isNot(contains('部分相符')),
    );
  });
}
