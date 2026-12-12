import 'package:flutter_test/flutter_test.dart';
import 'package:emotune_diary/mood_analyzer.dart';

MoodRecord rec(DateTime date, int level) =>
    MoodRecord(date: date, level: level);

void main() {
  // 기준 시각: 2026-12-08 20:00
  final now = DateTime(2026, 12, 8, 20);

  group('levelFromEmotion', () {
    test('5단계 에너지 수준을 -2 ~ +2로 변환한다', () {
      expect(MoodAnalyzer.levelFromEmotion('매우 높음'), 2);
      expect(MoodAnalyzer.levelFromEmotion('높음'), 1);
      expect(MoodAnalyzer.levelFromEmotion('보통'), 0);
      expect(MoodAnalyzer.levelFromEmotion('낮음'), -1);
      expect(MoodAnalyzer.levelFromEmotion('매우 낮음'), -2);
      expect(MoodAnalyzer.levelFromEmotion('알수없음'), 0);
    });

    test('이전 버전의 기분 이름도 같은 값으로 변환한다', () {
      expect(MoodAnalyzer.levelFromEmotion('매우 좋음'), 2);
      expect(MoodAnalyzer.levelFromEmotion('좋음'), 1);
      expect(MoodAnalyzer.levelFromEmotion('나쁨'), -1);
      expect(MoodAnalyzer.levelFromEmotion('매우 나쁨'), -2);
    });
  });

  group('normalizeEmotion', () {
    test('예전 이름은 새 이름으로, 새 이름은 그대로 둔다', () {
      expect(MoodAnalyzer.normalizeEmotion('매우 좋음'), '매우 높음');
      expect(MoodAnalyzer.normalizeEmotion('나쁨'), '낮음');
      expect(MoodAnalyzer.normalizeEmotion('보통'), '보통');
      expect(MoodAnalyzer.normalizeEmotion('높음'), '높음');
    });
  });

  group('evaluate', () {
    test('기록이 1개뿐이면 경고가 없다', () {
      final alert = MoodAnalyzer.evaluate(
        [rec(DateTime(2026, 12, 8), -2)],
        asOf: now,
      );
      expect(alert.isActive, isFalse);
    });

    test('하루 간격으로 4단계 급락하면 severe, down 경고', () {
      final alert = MoodAnalyzer.evaluate(
        [
          rec(DateTime(2026, 12, 7), 2),
          rec(DateTime(2026, 12, 8), -2),
        ],
        asOf: now,
      );
      expect(alert.level, MoodAlertLevel.severe);
      expect(alert.direction, MoodDirection.down);
      expect(alert.reasons, isNotEmpty);
    });

    test('같은 급변이라도 최근 3일을 넘으면 경고가 자동 해제된다', () {
      final alert = MoodAnalyzer.evaluate(
        [
          rec(DateTime(2026, 12, 1), 2),
          rec(DateTime(2026, 12, 2), -2),
        ],
        asOf: now,
      );
      expect(alert.isActive, isFalse);
    });

    test('기록 간격이 길면 급변이 아니라 caution으로 처리한다', () {
      final alert = MoodAnalyzer.evaluate(
        [
          rec(DateTime(2026, 12, 1), 2),
          rec(DateTime(2026, 12, 8), -2),
        ],
        asOf: now,
      );
      expect(alert.level, MoodAlertLevel.caution);
    });

    test('3회 연속 하락하고 총 변화가 3단계 이상이면 caution', () {
      final alert = MoodAnalyzer.evaluate(
        [
          rec(DateTime(2026, 12, 6), 1),
          rec(DateTime(2026, 12, 7), 0),
          rec(DateTime(2026, 12, 8), -2),
        ],
        asOf: now,
      );
      expect(alert.isActive, isTrue);
      expect(alert.direction, MoodDirection.down);
    });

    test('안정적인 기록은 경고가 없다', () {
      final alert = MoodAnalyzer.evaluate(
        [
          rec(DateTime(2026, 12, 4), 0),
          rec(DateTime(2026, 12, 5), 1),
          rec(DateTime(2026, 12, 6), 0),
          rec(DateTime(2026, 12, 7), 0),
          rec(DateTime(2026, 12, 8), 1),
        ],
        asOf: now,
      );
      expect(alert.isActive, isFalse);
    });

    test('입력 리스트의 순서를 변경하지 않는다', () {
      final input = [
        rec(DateTime(2026, 12, 8), -2),
        rec(DateTime(2026, 12, 7), 2),
      ];
      MoodAnalyzer.evaluate(input, asOf: now);
      expect(input.first.level, -2);
    });
  });
}
