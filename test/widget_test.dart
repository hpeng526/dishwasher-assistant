import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dishwasher_assistant/main.dart';
import 'package:dishwasher_assistant/panel.dart';

void main() {
  testWidgets('首页与说明书速查', (tester) async {
    await tester.pumpWidget(const Assistant());
    expect(find.text('v$appVersion'), findsOneWidget);
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: $appVersion+'),
    );
    expect(find.text('拍摄面板视频'), findsOneWidget);
    expect(find.text('从相册选择'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu_book_outlined));
    await tester.pumpAndSettle();
    expect(find.text('指示灯速查'), findsOneWidget);
  });
  List<Reading> sample(Set<int> steady, Set<int> blink) => List.generate(
    lamps.length,
    (i) => classify(
      List.generate(
        18,
        (k) =>
            steady.contains(i) || blink.contains(i) && k % 10 < 5 ? 95.0 : 4.0,
      ),
    ),
  );
  test('短视频能区分烘干闪烁与常亮程序灯', () {
    final v = diagnose(sample({0, 1, 5, 9}, {3}));
    expect(v.title, '智洗 · 烘干中');
    expect(v.notes.join(), contains('补充'));
    expect(diagnose(sample({9, 3}, {})).title, contains('已选择'));
  });
  test('智洗程序灯闪烁时显示运行中', () {
    final result = diagnose(sample({0, 3, 5}, {1, 9}));
    expect(result.title, '智洗 · 运行中');
    expect(result.warning, isFalse);
    expect(result.notes.join(), contains('说明书第 11 页'));
    expect(result.notes.join(), contains('ECONAVI 正在判断节能条件'));
  });
  test('智洗灯常亮且 ECONAVI 闪烁也表示运行中', () {
    final result = diagnose(sample({3, 5, 9}, {1}));
    expect(result.title, '智洗 · 运行中');
    expect(result.notes.join(), contains('第 14 页'));
    expect(diagnose(sample({1, 3, 5, 9}, {})).title, '已选择「智洗」');
  });
  test('闪烁的烘干灯表示相应功能在运转', () {
    expect(diagnose(sample({9}, {4})).title, '智洗 · 送风中');
    expect(diagnose(sample({3, 9}, {5})).title, '智洗 · 保持干燥中');
    expect(diagnose(sample({}, {3})).title, '烘干中');
    final result = diagnose(sample({9}, {3, 5}));
    expect(result.title, '智洗 · 运行中');
    expect(result.notes.join(), isNot(contains('附加设置')));
  });
  test('安装试运行灯和设置代码不会误报程序冲突', () {
    final trial = diagnose(sample({8, 12}, {}));
    expect(trial.title, '安装试运行模式');
    expect(trial.notes.join(), contains('是否已按下开始键'));
    expect(diagnose(sample({}, {8, 12})).title, '未收录的灯光组合');
    for (final (lamps, name) in [
      ({4, 9, 10}, '地域设置'),
      ({3, 4, 10}, '烘干加强设置'),
      ({2, 3}, 'ECONAVI 运转设置'),
      ({2, 4, 10}, '洗剂投放提示音设置'),
    ]) {
      final result = diagnose(sample(lamps, {}));
      expect(result.title, '检测到设置灯光');
      expect(result.notes.join(), contains(name));
    }
    expect(diagnose(sample({4, 9}, {})).title, '已选择「智洗」');
  });
  test('预约灯和不支持预约的程序同时亮时提示核对', () {
    expect(diagnose(sample({6, 9}, {})).title, '已选择 4 小时预约');
    for (final mode in [8, 13, 14]) {
      final result = diagnose(sample({6, mode}, {}));
      expect(result.title, '请核对预约灯');
      expect(result.warning, isTrue);
    }
  });
  test('全亮需结合报警声核对机门，补盐后提示可能延迟熄灭', () {
    final all = diagnose(
      sample(Set.of(List.generate(lamps.length, (i) => i)), {}),
    );
    expect(all.title, '显示区全亮');
    expect(all.notes.join(), contains('伴随报警声'));
    final salt = diagnose(sample({0}, {}));
    expect(salt.title, '专用盐不足提示');
    expect(salt.notes.join(), contains('一段时间才熄灭'));
  });
  test('报警组合必须同步', () {
    final s = sample({}, {9, 10});
    expect(diagnose(s).title, '疑似供水不良');
    s[9] = (light: Light.blink, trace: s[10].trace.map((b) => !b).toList());
    expect(diagnose(s).title, contains('核对'));
    expect(diagnose(sample({}, {8, 10, 12})).title, '疑似排水不良');
    final extraProgram = diagnose(sample({11}, {9, 10}));
    expect(extraProgram.title, '未收录的灯光组合');
    expect(extraProgram.notes.join(), contains('节能常亮'));
    expect(diagnose(sample({}, {})).title, '未检测到亮灯');
  });
}
