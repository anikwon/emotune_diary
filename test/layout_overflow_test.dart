// 화면 회전·키보드 입력 시 레이아웃 깨짐(노란·검은 줄무늬 overflow 경고) 회귀 테스트.
//
// Flutter 테스트에서는 overflow가 생기면 예외로 보고되므로,
// 각 화면을 여러 화면 크기(세로/가로)와 키보드 높이로 그려 보고 예외가 없는지 확인합니다.
import 'package:emotune_diary/api_key_store.dart';
import 'package:emotune_diary/diary_dialogs.dart';
import 'package:emotune_diary/donation/donation_page.dart';
import 'package:emotune_diary/feedback_dialog.dart';
import 'package:emotune_diary/graph_dialog.dart';
import 'package:emotune_diary/home_layout.dart';
import 'package:emotune_diary/main.dart' show DiaryWritePage;
import 'package:emotune_diary/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:table_calendar/table_calendar.dart';

/// 테스트할 화면 조건
class ScreenCase {
  const ScreenCase(this.name, this.width, this.height,
      {this.keyboard = 0, this.textScale = 1.0});

  final String name;
  final double width;
  final double height;

  /// 키보드 높이 (0 = 키보드 없음)
  final double keyboard;

  /// 글꼴 크기 배율 (휴대폰 설정에서 글꼴을 키운 경우)
  final double textScale;

  @override
  String toString() => name;
}

// 논리 픽셀 기준. 갤럭시 노트20 울트라(약 412x883)와 작은 폰(360x640)
const screens = [
  ScreenCase('세로', 412, 883),
  ScreenCase('가로', 883, 412),
  ScreenCase('세로+키보드', 412, 883, keyboard: 330),
  ScreenCase('가로+키보드', 883, 412, keyboard: 200),
  ScreenCase('작은 폰 세로', 360, 640),
  ScreenCase('작은 폰 가로', 640, 360),
  ScreenCase('작은 폰 가로+키보드', 640, 360, keyboard: 180),
  ScreenCase('큰 글꼴 세로+키보드', 412, 883, keyboard: 330, textScale: 1.3),
  ScreenCase('큰 글꼴 가로+키보드', 883, 412, keyboard: 200, textScale: 1.3),
];

/// 화면 크기와 키보드 높이를 테스트 화면에 적용
void applyScreen(WidgetTester tester, ScreenCase s) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(s.width, s.height);
  tester.view.viewInsets = FakeViewPadding(bottom: s.keyboard);
  tester.platformDispatcher.textScaleFactorTestValue = s.textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// 버튼을 눌러 다이얼로그를 여는 테스트용 앱
Widget dialogLauncher(WidgetBuilder dialog) => MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showDialog(context: context, builder: dialog),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

Future<void> openDialog(WidgetTester tester, WidgetBuilder dialog) async {
  await tester.pumpWidget(dialogLauncher(dialog));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// 메인 화면과 비슷한 크기의 달력
Widget calendar() => TableCalendar(
      firstDay: DateTime.utc(2000, 1, 1),
      lastDay: DateTime.utc(2100, 12, 31),
      focusedDay: DateTime.utc(2026, 12, 13),
      daysOfWeekHeight: 24,
      rowHeight: 40,
    );

Widget diaryList() => ListView(
      children: [
        for (var i = 0; i < 5; i++) const SizedBox(height: 224, child: Card()),
      ],
    );

/// 경고 박스와 비슷한 높이
Widget warningBox() => Container(height: 190, color: Colors.orange.shade50);

/// 그래프용 DB 행 (오늘부터 거슬러 올라가며)
List<Map<String, dynamic>> sampleRows() {
  final today = DateTime.now();
  const levels = ['매우 높음', '매우 낮음', '높음', '낮음', '보통'];
  return [
    for (var i = 0; i < 100; i++) // 그래프를 여러 2주 페이지로 넘겨 볼 수 있도록 100일치
      {
        'date': today.subtract(Duration(days: i)).toString(),
        'emotion': levels[i % levels.length],
        'energy': null,
        'mood': i.isEven ? (i % 10) + 1 : null,
        'source': 'manual',
      },
  ];
}

/// 보안 저장소 플러그인 없이 쓰는 가짜 키 보관소
class FakeKeyStore extends ApiKeyStore {
  @override
  Future<String?> read() async => 'sk-ant-test-key-1234';
}

void main() {
  testWidgets('검증용: 예전 메인 화면 배치는 가로 화면에서 overflow 예외가 난다', (tester) async {
    applyScreen(tester, screens[1]); // 가로
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: AppBar(),
        body: Column(
          children: [calendar(), warningBox(), Expanded(child: diaryList())],
        ),
      ),
    ));
    // 테스트가 overflow를 실제로 잡아내는지 확인 (예전 문제 재현)
    expect(tester.takeException(), isA<FlutterError>());
  });

  for (final s in screens) {
    group('$s', () {
      testWidgets('메인 화면 배치 (달력+경고+목록)', (tester) async {
        applyScreen(tester, s);
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            appBar: AppBar(),
            body: HomeLayout(
              calendar: calendar(),
              warning: warningBox(),
              list: diaryList(),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('일기 추가: 에너지 선택 창', (tester) async {
        applyScreen(tester, s);
        await openDialog(tester, (_) => const EnergyPickerDialog());
        expect(tester.takeException(), isNull);
      });

      testWidgets('일기 수정 창 (AI 안내 포함)', (tester) async {
        applyScreen(tester, s);
        final controller = TextEditingController(text: '오늘은 ' * 200);
        addTearDown(controller.dispose);
        await openDialog(
          tester,
          (_) => EditDiaryDialog(
            controller: controller,
            initialEmotion: '보통',
            aiInfo: 'AI 분석 기록 · 에너지 7 / 기분 6\n'
                '에너지를 직접 바꾸면 직접 기록으로 바뀝니다 (기분 점수는 유지).',
          ),
        );
        expect(tester.takeException(), isNull);
      });

      for (final aiMode in [false, true]) {
        testWidgets('일기 작성 화면 (aiMode: $aiMode, 전송 안내 표시)', (tester) async {
          applyScreen(tester, s);
          final controller = TextEditingController(text: '긴 일기 ' * 300);
          addTearDown(controller.dispose);
          await tester.pumpWidget(MaterialApp(
            home: DiaryWritePage(
              contentController: controller,
              onSave: () async => null,
              aiMode: aiMode,
              sendsTextForMood: true,
            ),
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('그래프 창 (오늘 페이지, 이전 페이지)', (tester) async {
        applyScreen(tester, s);
        await openDialog(
          tester,
          (_) => MoodGraphDialog(diaryEntries: sampleRows()),
        );
        // 처음엔 오늘이 끝나는 2주: 돌아가기 버튼 없음
        expect(find.text('2주간 변화'), findsOneWidget);
        expect(find.text('오늘 날짜로 돌아가기'), findsNothing);
        expect(tester.takeException(), isNull);

        // 오른쪽으로 밀어 이전 2주로 → 돌아가기 버튼 표시
        // 키보드가 올라온 작은 가로 화면에서는 그래프가 화면 밖일 수 있어 먼저 스크롤
        await tester.ensureVisible(find.byType(PageView));
        await tester.pumpAndSettle();
        await tester.fling(find.byType(PageView), const Offset(400, 0), 1000);
        await tester.pumpAndSettle();
        expect(find.text('오늘 날짜로 돌아가기'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 돌아가기 → 다시 오늘 페이지
        await tester.ensureVisible(find.text('오늘 날짜로 돌아가기'));
        await tester.tap(find.text('오늘 날짜로 돌아가기'));
        await tester.pumpAndSettle();
        expect(find.text('오늘 날짜로 돌아가기'), findsNothing);
      });

      testWidgets('개발자 후원 화면', (tester) async {
        applyScreen(tester, s);
        await tester.pumpWidget(const MaterialApp(home: DonationPage()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('의견 보내기 창', (tester) async {
        applyScreen(tester, s);
        await openDialog(tester, (_) => const FeedbackDialog());
        await tester.enterText(find.byType(TextField), '긴 의견 ' * 100);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('설정 화면', (tester) async {
        applyScreen(tester, s);
        await tester.pumpWidget(
          MaterialApp(home: SettingsPage(keyStore: FakeKeyStore())),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    });
  }
}
