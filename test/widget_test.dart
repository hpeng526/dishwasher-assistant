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
    expect(v.title, '智洗 · 可能正在烘干');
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
  test('报警组合必须同步', () {
    final s = sample({}, {9, 10});
    expect(diagnose(s).title, '疑似供水不良');
    s[9] = (light: Light.blink, trace: s[10].trace.map((b) => !b).toList());
    expect(diagnose(s).title, contains('核对'));
    expect(diagnose(sample({}, {8, 10, 12})).title, '疑似排水不良');
    expect(diagnose(sample({}, {})).title, '暂时无法判断');
  });
}
