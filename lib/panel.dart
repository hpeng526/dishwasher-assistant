import 'dart:math';
import 'dart:typed_data';

// Positions in panel coordinates, measured from the reservation clock.
// The program key is at (570,0), so the power button may be cropped.
const lamps = [
  ('专用盐', -77, -2, 47),
  ('ECONAVI', -71, 21, 25),
  ('30分', 158, -2, 32),
  ('60分', 190, -2, 30),
  ('送风', 231, -2, 30),
  ('保持干燥', 168, 24, 56),
  ('4h 后', 228, 26, 36),
  ('高温除菌', 317, -2, 57),
  ('超快速', 383, -2, 46),
  ('智洗', 438, -2, 36),
  ('强洗', 494, -2, 36),
  ('节能', 317, 26, 36),
  ('自洁', 383, 26, 36),
  ('预洗', 438, 26, 36),
  ('仅烘干', 494, 26, 46),
];

class Panel {
  final double x, y, dx, dy;
  const Panel(this.x, this.y, this.dx, this.dy);
  (double, double) at(num u, num v) => (
    x + (dx * u - dy * v) / 570,
    y + (dy * u + dx * v) / 570,
  );
  bool fits(int w, int h) {
    if (dx < w * .23 || dy.abs() > dx * .22) return false;
    for (final u in [-102, 520]) {
      for (final v in [-14, 38]) {
        final (a, b) = at(u, v);
        if (a < 0 || a >= w - 1 || b < 0 || b >= h - 1) return false;
      }
    }
    return true;
  }
}

class Pixels {
  final Uint8List rgba;
  final int w, h;
  const Pixels(this.rgba, this.w, this.h);

  // Integral image of local edges. Match the three printed keys with quiet
  // margins on both sides to suppress horizontal seams on the door.
  Panel? locate() {
    const width = 720;
    final ratio = w / width, height = (h * width / w).round();
    if (height < 55 || height > 1800) return null;
    final green = Uint8List(width * height);
    for (int j = 0; j < height; j++) {
      final base = (j * ratio).floor() * w;
      for (int i = 0; i < width; i++) {
        green[j * width + i] = rgba[4 * (base + (i * ratio).floor()) + 1];
      }
    }
    final sums = Int32List(green.length);
    for (int j = 1; j < height - 1; j++) {
      int row = 0;
      for (int i = 1; i < width - 1; i++) {
        final k = j * width + i;
        row += ((green[k - 1] - green[k + 1]).abs() +
                (green[k - width] - green[k + width]).abs() -
                8)
            .clamp(0, 85);
        sums[k] = sums[k - width] + row;
      }
    }
    double box(int x, int y, int r) {
      final a = (y - r) * width + x, b = (y + r) * width + x;
      return (sums[b + r] - sums[b - r] - sums[a + r] + sums[a - r]) /
          (4 * r * r);
    }

    double best = 42;
    (int, int, int, int)? pick;
    void score(int x, int y, int d, int t) {
      final r = (d / 42).round(),
          gap = (d * .065).round(),
          dy = (d * .044).round();
      if (x < d * .16 ||
          x + d + gap + r >= width - 1 ||
          min(y, y + t) < r + 2 ||
          max(y, y + t) + dy + r >= height - 1) {
        return;
      }
      double value = 0;
      for (final f in const [0.0, .158, 1.0]) {
        final u = x + (f * d).round(), v = y + (f * t).round();
        final icon = box(u, v, r),
            label = box(u, v + dy, r),
            sides = box(u - gap, v, r) + box(u + gap, v, r);
        if (icon < 6 || label < 3 || sides > icon * 1.25) return;
        value += min(icon, 42.0) + .43 * min(label, 30.0) - .7 * sides;
      }
      if (value > best) {
        best = value;
        pick = (x, y, d, t);
      }
    }

    for (int d = 205; d <= 580; d += 6) {
      final step = (d / 74).round(), r = (d / 42).round();
      for (int x = (d * .16).ceil(); x + d + r < width; x += step) {
        for (int y = r + 2; y < height - r - 2; y += step) {
          if (box(x, y, r) < 6) continue;
          for (int j = -4; j <= 4; j++) {
            score(x, y, d, 2 * j * step);
          }
        }
      }
    }
    if (pick == null) return null;
    final (a, b, l, m) = pick!;
    for (int x = a - 6; x <= a + 6; x++) {
      for (int y = b - 6; y <= b + 6; y++) {
        for (int d = l - 9; d <= l + 9; d++) {
          for (int t = m - 9; t <= m + 9; t++) {
            score(x, y, d, t);
          }
        }
      }
    }
    final (x, y, d, t) = pick!;
    final result = Panel(x * ratio, y * ratio, d * ratio, t * ratio);
    return result.fits(w, h) ? result : null;
  }

  List<double> read(Panel panel) {
    if (!panel.fits(w, h)) throw const FormatException('灯位超出画面，请重新定位');
    return lamps.map((lamp) {
      final (_, x, y, width) = lamp;
      final bg = <double>[], ink = <double>[];
      for (int j = -11; j <= 11; j++) {
        for (int i = -(width ~/ 2); i <= width ~/ 2; i++) {
          final (u, v) = panel.at(x + i, y + j);
          final k = (v.round() * w + u.round()) * 4;
          final r = rgba[k],
              g = rgba[k + 1],
              b = rgba[k + 2],
              peak = max(r, max(g, b));
          final signal = peak + .65 * (peak - min(r, min(g, b)));
          (j.abs() > 9 || i.abs() > width * .46 ? bg : ink).add(signal);
        }
      }
      ink.sort();
      bg.sort();
      return max(0.0, ink[(ink.length * .91).floor()] - bg[bg.length ~/ 2]);
    }).toList();
  }
}

enum Light { off, steady, blink }

const descriptions = ['未亮', '常亮', '闪烁'];
typedef Reading = ({Light light, List<bool> trace});
Reading classify(List<double> values) {
  final sorted = values.toList()..sort();
  final n = sorted.length,
      lo = sorted[(n * .14).floor()],
      hi = sorted[(n * .86).floor()];
  final trace = values.map((v) => v >= (lo + hi) / 2).toList();
  int changes = 0;
  for (int i = 1; i < n; i++) {
    if (trace[i] != trace[i - 1]) changes++;
  }
  final blink =
      n >= 10 &&
      hi > 55 &&
      hi - lo > max(35, hi * .38) &&
      changes >= 2 &&
      changes <= n * .55;
  return (
    light:
        blink
            ? Light.blink
            : sorted[n ~/ 2] > 58
            ? Light.steady
            : Light.off,
    trace: trace,
  );
}

typedef Verdict = ({String title, List<String> notes, bool warning});
Verdict diagnose(List<Reading> readings, {bool manual = false}) {
  final ids = List.generate(lamps.length, (i) => i);
  bool lit(int i) => readings[i].light != Light.off;
  bool blink(int i) => readings[i].light == Light.blink;
  final flashing = ids.where(blink).toList(),
      modes = ids.where((i) => i >= 8 && lit(i)).toList();
  bool exact(List<int> group) =>
      group.length == flashing.length && group.every(blink);
  final notes = <String>[];
  String title = '暂时无法判断';
  bool warning = false;
  if (exact([9, 10]) || exact([8, 10, 12])) {
    final water = flashing.length == 2;
    final ref = readings[flashing.first].trace;
    final sync =
        !manual &&
        ref.isNotEmpty &&
        flashing.every((i) {
          final trace = readings[i].trace;
          int mismatch = 0;
          for (int j = 0; j < ref.length; j++) {
            if (ref[j] != trace[j]) mismatch++;
          }
          return mismatch <= ref.length * .12;
        });
    title = sync ? (water ? '疑似供水不良' : '疑似排水不良') : '需要核对闪烁节奏';
    warning = true;
    notes.add(
      '${flashing.map((i) => lamps[i].$1).join('、')} 同时闪烁并伴有报警声时，提示${water ? '供水' : '排水'}不良。请排除历史异常回显。',
    );
    notes.add(
      water ? '确认报警后先断开电源，检查水阀、供水及进水接头。' : '确认报警后先断开电源，检查过滤网。按说明书第 18 页操作排水。',
    );
    notes.add('进水无法停止时请关闭进水总阀，不要拔电源插头，联系松下客服。');
  } else if (ids.every((i) => readings[i].light == Light.steady)) {
    title = '疑似机门未关到位';
    warning = true;
    notes.add('请排除开机短暂全亮。持续全亮并报警时，请确认左右门锁均已锁好。');
  } else if (modes.length > 1 || [2, 3, 4].where(lit).length > 1) {
    title = '请核对灯位';
    warning = true;
    notes.add('检测到互斥选项，请避开反光或重新定位。');
  } else if (lit(6)) {
    title = '已选择 4 小时预约';
    notes.add('请确认是否按下开始键。无法从画面判断剩余等待时间。');
  } else if (modes.isNotEmpty) {
    final mode = modes.first, name = lamps[mode].$1;
    final drying = [2, 3, 4, 5].where(blink).toList();
    if (!blink(mode) && mode != 13 && drying.length == 1) {
      final d = drying.first;
      title =
          '$name · 可能正在${d == 4
              ? '送风'
              : d == 5
              ? '保持干燥'
              : '烘干'}';
      notes.add('「$name」常亮，「${lamps[d].$1}」反复亮灭。根据说明书第 11 页推测当前阶段。');
    } else if (blink(mode)) {
      title = '$name · 可能正在运行';
      notes.add('程序灯反复亮灭，无法确定具体工序。');
    } else {
      title = '已选择「$name」';
      notes.add('程序灯常亮，无法仅凭此确认是否已启动或暂停。');
    }
  } else if (lit(0)) {
    title = '专用盐不足提示';
  } else {
    notes.add('没有读到明确的程序灯。请检查面板位置，灯全灭也可能是自动熄屏。');
  }
  if (!warning) {
    final extra = [7, 2, 3, 4, 5].where(lit).map((i) => lamps[i].$1);
    if (extra.isNotEmpty) {
      notes.add(
        '附加设置 · ${extra.join('、')}。${lit(2) || lit(3) ? '烘干时长是设置值，无法据此确定剩余时间。' : ''}',
      );
    }
    if (lit(1) && lit(9)) {
      notes.add(blink(1) ? 'ECONAVI 正在判断节能条件。' : 'ECONAVI 已进入节能模式。');
    }
    if (lit(0)) notes.add('专用盐灯亮，请及时补充洗碗机专用盐。');
  }
  return (title: title, notes: notes, warning: warning);
}
