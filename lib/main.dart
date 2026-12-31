import 'dart:io';
import 'package:flutter/material.dart' hide Clip;
import 'package:image_picker/image_picker.dart';
import 'panel.dart';
import 'scan.dart';

const appVersion = '1.0.4';
const ink = Color(0xff192342),
    blue = Color(0xff5349de),
    muted = Color(0xff586580);
void main() => runApp(const Assistant());

class Assistant extends StatelessWidget {
  const Assistant({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '洗碗机助手',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: blue),
      scaffoldBackgroundColor: const Color(0xfff4f6ff),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: ink,
        scrolledUnderElevation: 0,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: blue,
          minimumSize: const Size(0, 54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    ),
    home: const Scanner(),
  );
}

class Scanner extends StatefulWidget {
  const Scanner({super.key});
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> {
  final picker = ImagePicker();
  late Size dimensions;
  Clip? clip;
  ScanResult? scan;
  int turns = 0;
  List<Reading>? readings;
  Offset? first;
  String? busy, error;
  double? progress;
  int frame = 0;
  bool manual = false;
  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) recover();
  }

  Future<void> recover() async {
    try {
      final data = await picker.retrieveLostData();
      if (mounted &&
          data.files?.isNotEmpty == true &&
          busy == null &&
          clip == null) {
        await open(null, data.files!.first);
      }
    } catch (_) {
      if (mounted) setState(() => error = '无法恢复上次选择，请重新选择视频。');
    }
  }

  void reset() => setState(() {
    readings = null;
    clip = null;
    scan = null;
    manual = false;
    first = null;
    frame = 0;
    turns = 0;
    busy = null;
    progress = null;
    error = null;
  });
  Future<void> open(ImageSource? from, [XFile? recovered]) async {
    reset();
    setState(() => busy = '等待视频');
    try {
      final file =
          recovered ??
          await picker.pickVideo(
            source: from!,
            maxDuration: const Duration(seconds: 10),
          );
      if (!mounted) return;
      if (file == null) {
        reset();
        return;
      }
      setState(() => busy = '正在本机提取画面');
      final video = await Clip.open(file.path);
      final sample = await video.decode(0);
      dimensions = Size(sample.w.toDouble(), sample.h.toDouble());
      if (!mounted) return;
      setState(() {
        clip = video;
        busy = '正在定位操作面板';
      });
      final found = await video.find();
      if (!mounted) return;
      if (found == null) {
        setState(() => busy = null);
        return;
      }
      frame = found.index;
      await analyze(found.panel);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = null;
          error = '无法读取。请允许相机或照片访问，选择至少 1 秒的视频，或尝试 H.264 格式。';
        });
      }
    }
  }

  Future<void> analyze(Panel p, {bool byHand = false}) async {
    setState(() {
      busy = '正在比对指示灯';
      progress = 0;
      turns = p.turns;
      first = null;
      error = null;
    });
    try {
      final data = await clip!.analyze(p, frame, (v) {
        if (mounted) setState(() => progress = v);
      }, manual: byHand);
      if (mounted) {
        setState(() {
          busy = null;
          scan = data;
          readings = data.readings;
          manual = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = null;
          scan = null;
          error = e is FormatException ? e.message : '请拍全专用盐灯到程序键，或重新定位。';
        });
      }
    }
  }

  void point(Offset point) async {
    if (first == null) {
      setState(() {
        first = point;
        error = null;
      });
      return;
    }
    final a = first!;
    final pixels = await clip!.decode(frame);
    if (!mounted || clip == null || first != a || busy != null) return;
    final p = Panel(
      a.dx * pixels.w,
      a.dy * pixels.h,
      (point.dx - a.dx) * pixels.w,
      (point.dy - a.dy) * pixels.h,
    );
    if (!p.fits(pixels.w, pixels.h)) {
      setState(() {
        first = null;
        error = '请按预约、程序的顺序选点，拍全面板并尽量正对。';
      });
      return;
    }
    await analyze(p, byHand: true);
  }

  void guide() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder:
        (_) => const SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('指示灯速查', style: heading),
              gap,
              Text('运行与预约  ·  第 5、11–12 页', style: label),
              Text('相关模式灯反复亮灭表示工作中。4h 后亮表示选择了预约，仍需确认已按开始键。结束时响 6 声。'),
              gap,
              Text('节能与用盐  ·  第 5、10、14 页', style: label),
              Text('智洗时 ECONAVI 闪烁表示判断中，常亮表示进入节能模式。专用盐亮时请及时补充。'),
              gap,
              Text('异常提示  ·  第 18–19 页', style: label),
              Text(
                '智洗、强洗同步闪烁提示供水不良。强洗、超快速、自洁同步闪烁提示排水不良。持续全亮请检查机门，排除开机自检。请核对报警声和说明书。进水无法停止时关闭进水总阀，不要拔电源插头，联系松下客服。',
              ),
              gap,
              Text('仅适用于 NP-UW5BH6D。本工具依据画面推测状态，不分析报警声。', style: caption),
            ],
          ),
        ),
  );
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.document_scanner_outlined, color: blue),
            SizedBox(width: 9),
            Text('洗碗机助手', style: label),
            SizedBox(width: 7),
            Text('v$appVersion', style: caption),
          ],
        ),
        actions: [
          IconButton(
            onPressed: guide,
            tooltip: '说明书速查',
            icon: const Icon(Icons.menu_book_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              key: ValueKey(
                busy ??
                    (readings != null
                        ? 'result'
                        : clip == null
                        ? 'home'
                        : 'align'),
              ),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                if (busy != null) ...[
                  const SizedBox(height: 120),
                  box([
                    const Icon(
                      Icons.center_focus_strong,
                      size: 52,
                      color: blue,
                    ),
                    gap,
                    Text(busy!, style: label),
                    gap,
                    LinearProgressIndicator(value: progress),
                    gap,
                    const Text('视频留在你的设备上', style: caption),
                  ]),
                ] else ...[
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        error!,
                        style: const TextStyle(color: Color(0xffa03b00)),
                      ),
                    ),
                  if (clip == null) ...home() else ...review(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> home() => [
    Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          colors: [Color(0xff4942d2), Color(0xff6a79f4)],
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Panasonic   /   NP-UW5BH6D',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          gap,
          const Text(
            '识别洗碗机状态',
            style: TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Text(
            '对准面板，稳定拍摄 5–10 秒',
            style: TextStyle(color: Colors.white, fontSize: 15),
          ),
          gap,
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
            decoration: BoxDecoration(
              color: const Color(0xff252866),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white30),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Icon(Icons.schedule, color: Colors.white70),
                Icon(Icons.air, color: Colors.white70),
                Text(
                  '60分',
                  style: TextStyle(
                    color: Color(0xffffc3a3),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '智洗',
                  style: TextStyle(
                    color: Color(0xffffc3a3),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Icon(Icons.apps, color: Colors.white70),
                Icon(Icons.play_arrow_rounded, color: Colors.white70),
              ],
            ),
          ),
        ],
      ),
    ),
    gap,
    box([
      FilledButton.icon(
        onPressed: () => open(ImageSource.camera),
        icon: const Icon(Icons.videocam_outlined),
        label: const Text('拍摄面板视频', style: TextStyle(fontSize: 16)),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        onPressed: () => open(ImageSource.gallery),
        icon: const Icon(Icons.video_library_outlined),
        label: const Text('从相册选择', style: TextStyle(fontSize: 16)),
      ),
      gap,
      const Text(
        '免登录  ·  本机分析  ·  最多读取前 10 秒',
        textAlign: TextAlign.center,
        style: caption,
      ),
    ]),
    gap,
    box([
      const Text('拍摄建议', style: label),
      gap,
      tip(Icons.crop_free, '从左侧专用盐灯拍到右侧程序键'),
      tip(Icons.light_mode_outlined, '关闭闪光灯，避开面板反光'),
      tip(Icons.stay_current_landscape, '镜头保持水平，尽量靠近指示灯'),
      TextButton(onPressed: guide, child: const Text('查看说明书速查')),
    ]),
  ];
  List<Widget> review() {
    final data = readings;
    final result = data == null ? null : diagnose(data, manual: manual);
    final video = clip!;
    final panel = scan?.positions[frame];
    final shortSample =
        scan != null && scan!.count * video.ms < 3000 * video.frames.length;
    final aspect =
        turns.isOdd ? 1 / dimensions.aspectRatio : dimensions.aspectRatio;
    return [
      if (result != null)
        box([
          Text(manual ? '手动核对结果' : '面板识别结果', style: caption),
          const SizedBox(height: 6),
          Text(
            result.title,
            style: heading.copyWith(
              color: result.warning ? const Color(0xffa34c13) : blue,
            ),
          ),
          for (final note in result.notes)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                note,
                style: const TextStyle(fontSize: 15, height: 1.6, color: ink),
              ),
            ),
          if (shortSample || result.warning) ...[
            gap,
            Text(
              shortSample ? '短片不足 3 秒，建议补拍 5–10 秒核对闪烁。' : '如有异常，请同时核对机器的报警声。',
              style: caption,
            ),
          ],
        ])
      else
        box([
          const Text('定位操作面板', style: heading),
          gap,
          Text(
            first == null ? '点一下下图中「预约」时钟的中心。' : '再点「程序」九点图标的中心。',
            style: label,
          ),
        ]),
      gap,
      box([
        Row(
          children: [
            Expanded(
              child: Text(
                '${video.frames.length} 帧 · ${(video.ms / 1000).toStringAsFixed(1)} 秒',
                style: caption,
              ),
            ),
            TextButton(
              onPressed:
                  () => setState(() {
                    first = null;
                    readings = null;
                    scan = null;
                    error = null;
                  }),
              child: Text(data == null ? '重选两点' : '重新定位'),
            ),
          ],
        ),
        if (data == null)
          TextButton.icon(
            onPressed:
                () => setState(() {
                  turns = (turns + 1) % 4;
                  first = null;
                }),
            icon: const Icon(Icons.rotate_right),
            label: const Text('旋转画面'),
          )
        else
          Text(
            '${turns == 0 ? '' : '已校正方向 · '}${scan!.fixed ? '固定灯位' : '已跟踪 ${scan!.count} 帧'}${scan!.count == video.frames.length ? '' : ' · 跳过 ${video.frames.length - scan!.count} 帧'}',
            style: caption,
          ),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: aspect,
          child: RotatedBox(
            quarterTurns: turns,
            child: LayoutBuilder(
              builder:
                  (_, bounds) => GestureDetector(
                    onTapUp:
                        data != null
                            ? null
                            : (e) => point(
                              Offset(
                                e.localPosition.dx / bounds.maxWidth,
                                e.localPosition.dy / bounds.maxHeight,
                              ),
                            ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.memory(
                          video.frames[frame],
                          gaplessPlayback: true,
                        ),
                        if (first != null)
                          Positioned(
                            left: first!.dx * bounds.maxWidth - 9,
                            top: first!.dy * bounds.maxHeight - 9,
                            child: const Icon(
                              Icons.add_circle,
                              color: Colors.cyanAccent,
                              size: 18,
                            ),
                          ),
                        if (panel != null && data != null)
                          CustomPaint(painter: Boxes(panel, dimensions, data)),
                      ],
                    ),
                  ),
            ),
          ),
        ),
        if (data != null && panel == null)
          const Text('此帧未跟踪到原面板，已跳过。', style: caption),
        Slider(
          value: frame.toDouble(),
          min: 0,
          max: (video.frames.length - 1).toDouble(),
          divisions: video.frames.length - 1,
          onChanged:
              (v) => setState(() {
                frame = v.round();
                first = null;
              }),
        ),
        const Text(
          '拖动查看不同画面，核对指示灯。',
          style: caption,
          textAlign: TextAlign.center,
        ),
      ]),
      gap,
      if (data != null)
        box([
          const Text('核对灯光', style: label),
          const Text('点按灯名可切换未亮、常亮和闪烁。', style: caption),
          gap,
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (int i = 0; i < lamps.length; i++)
                ActionChip(
                  backgroundColor:
                      [
                        Colors.white,
                        const Color(0xffe2e9ff),
                        const Color(0xffd0f6ec),
                      ][data[i].light.index],
                  label: Text(
                    '${lamps[i].$1} · ${descriptions[data[i].light.index]}',
                  ),
                  onPressed:
                      () => setState(() {
                        data[i] = (
                          light: Light.values[(data[i].light.index + 1) % 3],
                          trace: <bool>[],
                        );
                        manual = true;
                      }),
                ),
            ],
          ),
        ]),
      gap,
      FilledButton.icon(
        onPressed: reset,
        icon: const Icon(Icons.refresh),
        label: const Text('重新选择视频'),
      ),
    ];
  }
}

const heading = TextStyle(
  fontSize: 22,
  fontWeight: FontWeight.w700,
  color: ink,
);
const label = TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: ink);
const caption = TextStyle(fontSize: 14, height: 1.6, color: muted);
const gap = SizedBox(height: 18);
Widget tip(IconData icon, String text) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Row(
    children: [
      Icon(icon, color: blue, size: 21),
      const SizedBox(width: 10),
      Expanded(child: Text(text, style: caption)),
    ],
  ),
);
Widget box(List<Widget> children) => Container(
  padding: const EdgeInsets.all(18),
  decoration: BoxDecoration(
    color: Colors.white,
    border: Border.all(color: const Color(0xffe8eafa)),
    borderRadius: BorderRadius.circular(22),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  ),
);

class Boxes extends CustomPainter {
  final Panel panel;
  final Size pixels;
  final List<Reading> readings;
  Boxes(this.panel, this.pixels, this.readings);
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / pixels.width;
    final pen =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1;
    for (int i = 0; i < lamps.length; i++) {
      final (_, x, y, w) = lamps[i];
      pen.color =
          readings[i].light == Light.off
              ? const Color(0x998aaaff)
              : const Color(0xff52ffcc);
      final path = Path();
      for (final (u, v) in [
        (x - w / 2, y - 11),
        (x + w / 2, y - 11),
        (x + w / 2, y + 11),
        (x - w / 2, y + 11),
      ]) {
        final (a, b) = panel.at(u, v);
        if (u < x && v < y) {
          path.moveTo(a * scale, b * scale);
        } else {
          path.lineTo(a * scale, b * scale);
        }
      }
      canvas.drawPath(path..close(), pen);
    }
  }

  @override
  bool shouldRepaint(Boxes oldDelegate) => true;
}
