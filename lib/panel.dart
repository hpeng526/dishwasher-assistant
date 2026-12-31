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
  double get length => sqrt(dx * dx + dy * dy);
  int get turns => (-atan2(dy, dx) / (pi / 2)).round() % 4;

  // Clockwise quarter turns, transforming the origin and the key vector.
  Panel rotated(int turns, int w, int h) => switch (turns % 4) {
    1 => Panel(h - 1 - y, x, -dy, dx),
    2 => Panel(w - 1 - x, h - 1 - y, -dx, -dy),
    3 => Panel(y, w - 1 - x, dy, -dx),
    _ => this,
  };
  (double, double) at(num u, num v) => (
    x + (dx * u - dy * v) / 570,
    y + (dy * u + dx * v) / 570,
  );
  bool fits(int w, int h) {
    if (length < 105 ||
        length < (turns.isOdd ? h : w) * .14 ||
        min(dx.abs(), dy.abs()) > length * .25) {
      return false;
    }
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
  ({Panel panel, double score})? locate(int turns, {Panel? near}) {
    final width = turns.isOdd ? h : w, height = turns.isOdd ? w : h;
    if (width < 150 || height < 55) return null;
    final prior = near?.rotated(turns, w, h);
    final ref = prior?.dx ?? 0;
    final left = prior == null ? 0 : max(0, (prior.x - ref * .32).floor());
    final right =
        prior == null ? width : min(width, (prior.x + ref * 1.6).ceil());
    final top = prior == null ? 0 : max(0, (prior.y - ref * .36).floor());
    final bottom =
        prior == null ? height : min(height, (prior.y + ref * .36).ceil());
    final start = switch (turns) {
      1 => (h - 1) * w,
      2 => w * h - 1,
      3 => w - 1,
      _ => 0,
    };
    final stepX = [1, -w, -1, w][turns], stepY = [w, 1, -w, -1][turns];
    final stride = right - left + 1;
    final sums = Int32List(stride * (bottom - top + 1));
    for (int y = max(top, 1); y < min(height - 1, bottom); y++) {
      int row = 0;
      final base = start + y * stepY;
      for (int x = max(1, left); x < min(width - 1, right); x++) {
        final i = (base + x * stepX) * 4 + 1;
        row += ((rgba[i - 4] - rgba[i + 4]).abs() +
                (rgba[i - w * 4] - rgba[i + w * 4]).abs() -
                8)
            .clamp(0, 85);
        final k = (y - top + 1) * stride + x - left + 1;
        sums[k] = sums[k - stride] + row;
      }
    }
    double box(int x, int y, int r) {
      final a = (y - top - r) * stride + x - left, b = a + 2 * r * stride;
      return (sums[b + r] - sums[b - r] - sums[a + r] + sums[a - r]) /
          (4 * r * r);
    }

    double best = 0;
    (int, int, int, int)? pick;
    void score(int x, int y, int d, int t) {
      final r = max(2, (d / 43).round()),
          gap = (d * .064).round(),
          dy = (d * .046).round();
      if (x < d * .18 ||
          x - gap - r < left ||
          x + d + gap + r >= right - 1 ||
          min(y, y + t) < top + r + 1 ||
          max(y, y + t) + dy + r >= bottom - 1) {
        return;
      }
      double value = 0;
      for (final f in const [0.0, .158, 1.0]) {
        final u = x + (d * f).round(), v = y + (t * f).round();
        final icon = box(u, v, r), label = box(u, v + dy, r);
        final sides =
            box(u - gap, v, r) +
            box(u + gap, v, r) +
            .5 * (box(u - gap, v + dy, r) + box(u + gap, v + dy, r));
        if (icon < 6 || label < 4 || sides > icon * 1.6) return;
        value += min(icon, 45.0) + .68 * min(label, 38.0) - .75 * sides;
      }
      // A fourth button to the right and blank areas between keys help
      // distinguish a control strip from captions on a screen recording.
      final extra = x + (d * 1.16).round(), ey = y + (t * 1.16).round();
      if (extra + r < right && ey - r >= top && ey + r < bottom) {
        value += .55 * min(40.0, box(extra, ey, r));
      }
      // Text overlays contain strokes in the gaps between the two rows of LEDs.
      for (final f in const [.225, .479, .615, .926]) {
        final u = x + (d * f).round(), v = y + (t * f).round();
        value -= .65 * min(40.0, box(u, v, max(2, r ~/ 2)));
      }
      // Screen chrome and subtitles often sit near an edge or across
      // discontinuous backgrounds. Controls share a uniform printed strip.
      // On downscaled videos a caption may have sharper edges than the
      // printed keys. Score LED color before discarding weaker candidates
      // in the same orientation. Tracking still relies on key edges alone,
      // so the position does not jump when the lights go out.
      const maxBonus = 90;
      if (value + (prior == null ? maxBonus : 0) <= best) return;
      final clearance = min(y + t ~/ 2, height - y - t ~/ 2) / height;
      if (clearance < .10) value *= .65;
      var low = 255, high = 0;
      for (final f in const [.067, .225, .46, .62, .925]) {
        final u = x + (d * f).round(), v = y + (t * f).round();
        final sample = rgba[4 * (start + v * stepY + u * stepX) + 1];
        low = min(low, sample);
        high = max(high, sample);
      }
      value -= min(85, max(0, high - low - 20)) * .85;
      if (prior == null && value + maxBonus > best) {
        // The gap between drying and program lamps provides a reference
        // for both rows. Only sample inside the span of the three keys.
        final bg =
            4 *
            (start +
                (x + (d * .48).round()) * stepX +
                (y + (t * .48).round()) * stepY);
        final baseRed = rgba[bg], baseTint = baseRed - rgba[bg + 1];
        int hits = 0;
        for (int i = 2; i < lamps.length; i++) {
          final (_, cx, cy, _) = lamps[i];
          final u = x + (d * cx / 570).round();
          final v = y + (t * cx / 570).round() + (cy > 0 ? dy : 0);
          final k = 4 * (start + u * stepX + v * stepY);
          final red = rgba[k];
          if (red > baseRed + 22 &&
              red + rgba[k + 1] > baseRed + rgba[bg + 1] + 12 &&
              red - rgba[k + 1] > max(14, baseTint + 12)) {
            if (++hits == 3) break;
          }
        }
        value += hits * (maxBonus / 3);
      }
      if (value > best) {
        best = value;
        pick = (x, y, d, t);
      }
    }

    final minD =
        prior == null ? max(140, (width * .15).ceil()) : (ref * .91).round();
    final maxD = prior == null ? (width * .8).round() : (ref * 1.09).round();
    for (int d = minD; d <= maxD; d += max(6, d ~/ 43)) {
      final step = max(3, d ~/ 60), r = max(2, (d / 43).round());
      final x0 =
          prior == null ? (d * .18).ceil() : (prior.x - ref * .14).round();
      final x1 = prior == null ? width - d - r : (prior.x + ref * .14).round();
      final y0 = prior == null ? r + 1 : (prior.y - ref * .16).round();
      final y1 = prior == null ? height - r - 1 : (prior.y + ref * .16).round();
      final tilt = prior?.dy.round() ?? 0;
      final spread = prior == null ? 5 : 3;
      for (
        int y = max(top + r + 1, y0);
        y < min(bottom - r - 1, y1);
        y += step
      ) {
        for (int x = max(left + r, x0); x < min(x1, right - r); x += step) {
          final icon = box(x, y, r);
          if (icon < 6) continue;
          final gap = (d * .064).round(), labelY = y + (d * .046).round();
          if (x - gap - r < left ||
              x + gap + r >= right ||
              labelY + r >= bottom ||
              box(x, labelY, r) < 4 ||
              box(x - gap, y, r) + box(x + gap, y, r) > icon * 1.6) {
            continue;
          }
          for (int j = -spread; j <= spread; j++) {
            score(x, y, d, tilt + j * step * 2);
          }
        }
      }
    }
    if (pick == null) return null;
    final range = max(4, pick!.$3 ~/ 70);
    for (final inc in [max(2, range ~/ 2), 1]) {
      final (a, b, l, m) = pick!;
      final span = inc == 1 ? max(2, range ~/ 2) : range;
      for (int x = a - span; x <= a + span; x += inc) {
        for (int y = b - span; y <= b + span; y += inc) {
          for (int d = l - span - 2; d <= l + span + 2; d += inc) {
            for (int t = m - span * 2; t <= m + span * 2; t += inc) {
              score(x, y, d, t);
            }
          }
        }
      }
    }
    final (x, y, d, t) = pick!;
    final p = Panel(
      x.toDouble(),
      y.toDouble(),
      d.toDouble(),
      t.toDouble(),
    ).rotated(-turns, width, height);
    return p.fits(w, h) ? (panel: p, score: best) : null;
  }

  // Keep competing orientations until we can compare them across frames.
  List<({Panel panel, double score})> candidates() {
    final choices = <({Panel panel, double score})>[];
    for (int turns = 0; turns < 4; turns++) {
      final candidate = locate(turns);
      if (candidate == null || candidate.score < 65) continue;
      final p = candidate.panel;
      final signals = _measure(p);
      final colored = signals.where((s) => s.colored).length;
      final span = p.length / (turns.isOdd ? h : w);
      final cx = (p.x + .5 * p.dx) / w, cy = (p.y + .5 * p.dy) / h;
      final edge = min(min(cx, 1 - cx), min(cy, 1 - cy));
      // White captions can be much brighter than the LEDs. Reward localized
      // color contrast instead of counting every bright patch as evidence.
      final rank =
          candidate.score +
          85 * span +
          22 * min(3, colored) -
          (edge < .15 ? 60 : 0);
      choices.add((panel: p, score: rank));
    }
    return choices;
  }

  List<double> read(Panel panel) =>
      _measure(panel).map((s) => s.value).toList();

  List<({double value, bool colored})> _measure(Panel panel) {
    if (!panel.fits(w, h)) throw const FormatException('灯位超出画面，请重新定位');
    return lamps.map((lamp) {
      final (_, x, y, width) = lamp;
      final bg = <double>[], ink = <double>[];
      final rimColor = <int>[], coreColor = <int>[];
      final green = lamp.$1 == 'ECONAVI';
      for (int j = -11; j <= 11; j++) {
        for (int i = -(width ~/ 2); i <= width ~/ 2; i++) {
          final (u, v) = panel.at(x + i, y + j);
          final k = (v.round() * w + u.round()) * 4;
          final r = rgba[k],
              g = rgba[k + 1],
              b = rgba[k + 2],
              peak = max(r, max(g, b));
          final signal = peak + .65 * (peak - min(r, min(g, b)));
          final rim = j.abs() > 9 || i.abs() > width * .46;
          (rim ? bg : ink).add(signal);
          (rim ? rimColor : coreColor).add(green ? g - r : r - g);
        }
      }
      ink.sort();
      bg.sort();
      coreColor.sort();
      rimColor.sort();
      final stroke = (ink.length * .91).floor(), border = bg.length ~/ 2;
      final brightness = max(0.0, ink[stroke] - bg[border]);
      final color = coreColor[stroke] - rimColor[border];
      // Recover faint red/orange lettering and the green ECONAVI symbol after
      // chroma subsampling. Require both brightness and local color evidence.
      final colored =
          brightness >= 32 && color >= 14 && coreColor[stroke] >= 16;
      return (
        // Avoid a discontinuity in the trace near an on/off transition.
        value:
            brightness +
            min(25, max(0, min(color, coreColor[stroke]))) *
                (brightness / 32).clamp(0, 1),
        colored: colored,
      );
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
  // Lettering can be dim on transition frames after video compression.
  // Keep the peak and range checks below independent of this duty threshold.
  final trace = values.map((v) => v >= lo + (hi - lo) * .4).toList();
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
  final active = ids.where((i) => i != 0 && lit(i)).toSet();
  const dryingStages = {2: '烘干', 3: '烘干', 4: '送风', 5: '保持干燥'};
  final drying = dryingStages.keys.where(blink).toList();
  bool steadyPattern(Set<int> group) =>
      active.length == group.length &&
      group.every((i) => readings[i].light == Light.steady);

  // These steady combinations are distinct from ordinary program selections.
  const settingPatterns = [
    ({4, 9, 10}, '地域设置', 10),
    ({3, 4}, '烘干加强设置', 13),
    ({3, 4, 10}, '烘干加强设置', 13),
    ({2, 3}, 'ECONAVI 运转设置', 13),
    ({2, 3, 10}, 'ECONAVI 运转设置', 13),
    ({2, 4}, '洗剂投放提示音设置', 14),
    ({2, 4, 10}, '洗剂投放提示音设置', 14),
  ];
  final setting =
      settingPatterns.where((pattern) => steadyPattern(pattern.$1)).firstOrNull;

  bool synced(List<int> group) {
    if (manual || group.length < 2) return false;
    // Comparing only to the first lamp can mark the group as synchronous
    // while rejecting a pair in the same group. Check all pairs instead.
    for (int i = 0; i < group.length; i++) {
      final ref = readings[group[i]].trace;
      if (ref.isEmpty) return false;
      for (int k = i + 1; k < group.length; k++) {
        final trace = readings[group[k]].trace;
        if (trace.length != ref.length) return false;
        int mismatch = 0;
        for (int j = 0; j < ref.length; j++) {
          if (trace[j] != ref[j]) mismatch++;
        }
        if (mismatch > ref.length * .12) return false;
      }
    }
    return true;
  }

  String names(Iterable<int> ids) => ids.map((i) => lamps[i].$1).join('、');
  const alarms = [
    ([9, 10], '供水不良'),
    ([8, 10, 12], '排水不良'),
  ];
  final matches = alarms.where((rule) => rule.$1.every(blink)).toList();
  final notes = <String>[];
  String title = '暂时无法判断';
  bool warning = false;
  if (matches.isNotEmpty || modes.where(blink).length > 1) {
    warning = true;
    final exact =
        matches.length == 1 &&
        flashing.length == matches.first.$1.length &&
        modes.length == matches.first.$1.length;
    final together = synced(flashing);
    notes.add('${names(flashing)}${together ? '同步闪烁' : '闪烁，尚未确认同步'}。');
    if (exact) {
      final (group, problem) = matches.single;
      title = together ? '疑似$problem' : '需要核对闪烁节奏';
      notes.add('说明书第 18 页中，${names(group)}同步闪烁并伴有报警声时提示$problem。请排除历史异常回显。');
      notes.add('如果进水无法停止，请关闭进水总阀，保持电源插头连接，并联系松下客服（第 19 页）。');
      notes.add(
        group.length == 2
            ? '进水可以停止时，确认报警后先断开电源，再检查水阀、供水及进水接头。'
            : '进水可以停止时，确认报警后先断开电源，再检查过滤网。按说明书第 18 页操作排水。',
      );
    } else {
      title = '未收录的灯光组合';
      notes.add('说明书第 18 页没有列出这组完整灯光，无法确定故障。');
      for (final (group, problem) in matches) {
        final extra = ids
            .where((i) => !group.contains(i) && (blink(i) || modes.contains(i)))
            .map(
              (i) => '${lamps[i].$1}${descriptions[readings[i].light.index]}',
            )
            .join('、');
        if (synced(group)) {
          notes.add(
            '「${names(group)}」同步闪烁与说明书的「$problem」提示部分相符，另有$extra，无法据此确诊。',
          );
        } else {
          notes.add('未确认${names(group)}同步闪烁，不能据此判断$problem。');
        }
      }
      notes.add('请核对灯框和报警声。若持续出现，请保留视频并联系松下客服。');
    }
  } else if (ids.every((i) => readings[i].light == Light.steady)) {
    title = '显示区全亮';
    warning = true;
    notes.add('说明书第 18 页指出，显示区全亮并伴随报警声时，应检查机门是否关到位。开机瞬间也会有灯短暂亮起。');
  } else if (steadyPattern({8, 12})) {
    title = '安装试运行模式';
    notes.add('「超快速」和「自洁」同时常亮，符合说明书第 22 页的试运行准备状态。请核对是否已按下开始键。');
  } else if (setting != null) {
    final (group, name, page) = setting;
    title = '检测到设置灯光';
    notes.add('「${names(group)}」常亮，与说明书第 $page 页的「$name」显示相符。若没有进入设置，请核对灯位。');
  } else if (modes.length > 1 || [2, 3, 4].where(lit).length > 1) {
    title = modes.length > 1 ? '无法确认当前程序' : '无法确认烘干设置';
    warning = true;
    final conflict = modes.length > 1 ? modes : [2, 3, 4].where(lit);
    notes.add(
      '同时检测到${conflict.map((i) => '${lamps[i].$1}${descriptions[readings[i].light.index]}').join('、')}，无法确定所选设置。',
    );
    notes.add('拖动下方进度条检查灯框。若框住字幕或按键，请点「重新定位」。若灯框准确，请拍摄 5–10 秒，记录完整亮灭过程。');
  } else if (lit(6)) {
    if (modes.any((i) => i == 8 || i == 13 || i == 14)) {
      title = '请核对预约灯';
      warning = true;
      notes.add('说明书第 12 页中，「${names(modes)}」不支持 4 小时预约。请核对「4h 后」和程序灯的位置。');
    } else {
      title = '已选择 4 小时预约';
      notes.add('请确认是否按下开始键。无法从画面判断剩余等待时间。');
    }
  } else if (modes.isNotEmpty) {
    final mode = modes.first, name = lamps[mode].$1;
    if (mode != 13 && drying.length == 1 && !blink(mode)) {
      final d = drying.single;
      title = '$name · ${dryingStages[d]}中';
      notes.add('「${lamps[d].$1}」反复亮灭。根据说明书第 11 页，对应功能正在运转。');
    } else if (blink(mode)) {
      title = '$name · 运行中';
      notes.add('「$name」程序灯闪烁。根据说明书第 11 页，模式灯反复亮灭表示正在运转。');
    } else if (mode == 9 && blink(1)) {
      title = '$name · 运行中';
    } else if (mode != 13 && drying.isNotEmpty) {
      title = '$name · 运行中';
      notes.add('「${names(drying)}」闪烁，说明相关功能在运转，暂时无法区分具体阶段。');
    } else {
      title = '已选择「$name」';
      notes.add('程序灯常亮，无法仅凭此确认是否已启动或暂停。');
    }
  } else if (active.length == 1 && drying.length == 1) {
    final d = drying.single;
    title = '${dryingStages[d]}中';
    notes.add('「${lamps[d].$1}」闪烁，说明对应功能正在运转。未检测到当前程序灯。');
  } else if (lit(0)) {
    title = '专用盐不足提示';
  } else if (active.isEmpty) {
    title = '未检测到亮灯';
    notes.add('面板可能处于自动熄屏或关闭状态。仅凭灯全灭无法判断程序是否已结束。');
  } else {
    notes.add('没有读到明确的程序灯。请核对灯框位置。');
  }
  if (!warning && setting == null) {
    final extra = [7, 2, 3, 4, 5].where((i) => lit(i) && !blink(i)).toList();
    if (extra.isNotEmpty) {
      notes.add(
        '附加设置 · ${names(extra)}。${extra.contains(2) || extra.contains(3) ? '烘干时长是设置值，无法据此确定剩余时间。' : ''}',
      );
    }
    if (lit(1) && lit(9)) {
      notes.add(blink(1) ? 'ECONAVI 正在判断节能条件（说明书第 14 页）。' : 'ECONAVI 已进入节能模式。');
    }
    if (lit(0)) {
      notes.add('专用盐灯亮，请及时补充洗碗机专用盐。刚补盐时，指示灯可能需要一段时间才熄灭。');
    }
  }
  return (title: title, notes: notes, warning: warning);
}
