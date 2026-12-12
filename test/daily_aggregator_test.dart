import 'package:emotune_diary/daily_aggregator.dart';
import 'package:emotune_diary/energy_scale.dart';
import 'package:flutter_test/flutter_test.dart';

ScoreRecord rec(DateTime date, {double? energy, double? mood}) =>
    ScoreRecord(date: date, energy: energy, mood: mood);

void main() {
  final from = DateTime(2026, 12, 7);
  final to = DateTime(2026, 12, 13);

  group('DailyAggregator.aggregate', () {
    test('같은 날짜의 여러 기록은 에너지·기분을 각각 산술평균한다', () {
      final points = DailyAggregator.aggregate(
        [
          rec(DateTime(2026, 12, 10, 9), energy: 4, mood: 6),
          rec(DateTime(2026, 12, 10, 21), energy: 8, mood: 3),
          rec(DateTime(2026, 12, 10, 23, 59), energy: 6, mood: 9),
        ],
        from: from,
        to: to,
      );

      expect(points, hasLength(1));
      expect(points.single.date, DateTime(2026, 12, 10));
      expect(points.single.energy, closeTo(6.0, 1e-9)); // (4+8+6)/3
      expect(points.single.mood, closeTo(6.0, 1e-9)); // (6+3+9)/3
    });

    test('기분 값이 없는 날은 기분이 null이다', () {
      final points = DailyAggregator.aggregate(
        [rec(DateTime(2026, 12, 9), energy: 4)],
        from: from,
        to: to,
      );
      expect(points.single.energy, 4);
      expect(points.single.mood, isNull);
    });

    test('한 날에 직접 기록과 AI 기록이 섞이면 있는 값끼리만 평균한다', () {
      final points = DailyAggregator.aggregate(
        [
          rec(DateTime(2026, 12, 9), energy: 3), // 기분 없는 기록
          rec(DateTime(2026, 12, 9), energy: 4, mood: 2), // 기분 있는 기록
        ],
        from: from,
        to: to,
      );
      expect(points.single.energy, closeTo(3.5, 1e-9)); // (3+4)/2
      expect(points.single.mood, closeTo(2.0, 1e-9)); // 기분은 하나뿐
    });

    test('결과는 날짜 오름차순이고 기록 없는 날은 포함하지 않는다', () {
      final points = DailyAggregator.aggregate(
        [
          rec(DateTime(2026, 12, 12), energy: 3, mood: 3),
          rec(DateTime(2026, 12, 8), energy: 5, mood: 5),
          rec(DateTime(2026, 12, 10), energy: 9, mood: 9),
        ],
        from: from,
        to: to,
      );
      expect(points.map((p) => p.date.day), [8, 10, 12]);
    });

    test('범위 양 끝 날짜는 포함하고, 밖의 기록은 제외한다 (시각 무시)', () {
      final points = DailyAggregator.aggregate(
        [
          rec(DateTime(2026, 12, 6, 23, 59), energy: 1, mood: 1), // 범위 전
          rec(DateTime(2026, 12, 7, 0, 0), energy: 2, mood: 2), // 시작일
          rec(DateTime(2026, 12, 13, 23, 59), energy: 3, mood: 3), // 종료일
          rec(DateTime(2026, 12, 14), energy: 4, mood: 4), // 범위 후
        ],
        // from/to에 시각이 있어도 날짜 단위로 비교해야 함
        from: DateTime(2026, 12, 7, 15),
        to: DateTime(2026, 12, 13, 8),
      );
      expect(points.map((p) => p.date.day), [7, 13]);
    });

    test('UTC로 저장된 날짜도 저장된 연·월·일 그대로 묶는다', () {
      // table_calendar는 선택 날짜를 UTC 자정으로 주므로 DB에 ...Z 형식으로 저장됨
      final points = DailyAggregator.aggregate(
        [
          rec(DateTime.utc(2026, 12, 10), energy: 4, mood: 4),
          rec(DateTime(2026, 12, 10, 20), energy: 6, mood: 8),
        ],
        from: from,
        to: to,
      );
      expect(points, hasLength(1));
      expect(points.single.energy, closeTo(5.0, 1e-9));
      expect(points.single.mood, closeTo(6.0, 1e-9));
    });

    test('기록이 없으면 빈 리스트', () {
      expect(DailyAggregator.aggregate([], from: from, to: to), isEmpty);
    });

    test('입력 리스트의 순서를 변경하지 않는다', () {
      final input = [
        rec(DateTime(2026, 12, 12), energy: 1),
        rec(DateTime(2026, 12, 8), energy: 2),
      ];
      DailyAggregator.aggregate(input, from: from, to: to);
      expect(input.first.energy, 1);
    });
  });

  group('DailyAggregator.movingAverage (7일 이동평균)', () {
    DailyPoint day(int d, {double? energy, double? mood}) =>
        DailyPoint(date: DateTime(2026, 12, d), energy: energy, mood: mood);

    test('그날 포함 최근 7일(d-6 ~ d)의 같은 항목 값만 평균한다', () {
      final ma = DailyAggregator.movingAverage([
        day(1, energy: 5), // 12/8 기준 7일 창(12/2~12/8) 밖
        day(2, energy: 1),
        day(5, energy: 2),
        day(8, energy: 3),
      ]);
      final last = ma.firstWhere((p) => p.date.day == 8);
      expect(last.energy, closeTo(2.0, 1e-9)); // (1+2+3)/3, 12/1은 제외
    });

    test('기록 없는 날은 0으로 치지 않고 계산에서 뺀다', () {
      final ma = DailyAggregator.movingAverage([
        day(1, energy: 4),
        day(7, energy: 2),
      ]);
      expect(ma.last.energy, closeTo(3.0, 1e-9)); // (4+2)/2, 빈 5일은 무시
    });

    test('에너지와 기분은 서로 섞지 않고 각각 평균한다', () {
      final ma = DailyAggregator.movingAverage([
        day(1, energy: 5, mood: 1),
        day(2, energy: 3, mood: 3),
      ]);
      expect(ma.last.energy, closeTo(4.0, 1e-9)); // (5+3)/2
      expect(ma.last.mood, closeTo(2.0, 1e-9)); // (1+3)/2
    });

    test('그날 그 항목 기록이 없으면 그 항목 이동평균도 null', () {
      final ma = DailyAggregator.movingAverage([
        day(1, energy: 3, mood: 4),
        day(2, energy: 5), // 기분 없음
      ]);
      expect(ma.last.energy, closeTo(4.0, 1e-9));
      expect(ma.last.mood, isNull); // 12/1 기분이 창 안에 있어도 만들지 않음
    });

    test('첫 기록은 자기 자신만의 평균 (그 값 그대로)', () {
      final ma = DailyAggregator.movingAverage([day(3, energy: 2, mood: 5)]);
      expect(ma.single.energy, 2);
      expect(ma.single.mood, 5);
    });

    test('월이 바뀌어도 날짜 차이를 정확히 계산한다', () {
      final ma = DailyAggregator.movingAverage([
        DailyPoint(
            date: DateTime(2026, 11, 26), energy: 5), // 12/2 기준 6일 전 → 포함
        DailyPoint(date: DateTime(2026, 11, 25), energy: 1), // 7일 전 → 제외
        DailyPoint(date: DateTime(2026, 12, 2), energy: 3),
      ]);
      expect(ma.last.date, DateTime(2026, 12, 2));
      expect(ma.last.energy, closeTo(4.0, 1e-9)); // (5+3)/2
    });

    test('입력 순서와 상관없이 날짜순으로 돌려주고, 입력은 변경하지 않는다', () {
      final input = [day(5, energy: 1), day(3, energy: 3)];
      final ma = DailyAggregator.movingAverage(input);
      expect(ma.map((p) => p.date.day), [3, 5]);
      expect(input.first.date.day, 5);
    });
  });

  group('ScoreRecord.fromRow (모두 5단계 1~5로 변환)', () {
    test('에너지 미기록(PC 일기에서 만든 일기)은 에너지를 비워 둔다', () {
      final r = ScoreRecord.fromRow({
        'date': '2026-12-10 00:00:00.000Z',
        'emotion': '미기록',
        'energy': null,
        'mood': null,
        'source': 'manual',
      });
      expect(r.energy, isNull);
      expect(r.mood, isNull);
    });

    test('AI 자동 기록은 에너지·기분 1~10점을 5단계로 바꾼다', () {
      final r = ScoreRecord.fromRow({
        'date': '2026-12-10 00:00:00.000Z',
        'emotion': '높음',
        'energy': 7,
        'mood': 4,
        'source': 'ai',
      });
      expect(r.energy, 4.0); // 7점 → 높음(4)
      expect(r.mood, 2.0); // 4점 → 낮음(2)
      expect(r.date.day, 10);
    });

    test('직접 기록은 고른 에너지 단계를 그대로, 기분은 AI 점수를 5단계로', () {
      final r = ScoreRecord.fromRow({
        'date': '2026-12-10 00:00:00.000Z',
        'emotion': '매우 높음',
        'energy': null,
        'mood': 9,
        'source': 'manual',
      });
      expect(r.energy, 5.0); // 매우 높음
      expect(r.mood, 5.0); // 9점 → 매우 높음
    });

    test('같은 상태면 직접 고른 에너지와 AI 기분이 같은 높이가 된다', () {
      // 예전 1~10 환산에서는 매우 높음=10, AI 9점=9로 어긋났던 경우
      final manual = ScoreRecord.fromRow({
        'date': '2026-12-10',
        'emotion': '매우 높음',
        'mood': 9,
      });
      expect(manual.energy, manual.mood);
    });

    test('기분 값이 없는 직접 기록은 기분이 null', () {
      final r = ScoreRecord.fromRow({
        'date': '2026-12-10 00:00:00.000Z',
        'emotion': '보통',
        'energy': null,
        'mood': null,
        'source': 'manual',
      });
      expect(r.energy, 3.0);
      expect(r.mood, isNull);
    });

    test('v3 이전 행(energy/mood 컬럼 없음)과 예전 이름도 읽을 수 있다', () {
      final r = ScoreRecord.fromRow({
        'date': '2026-12-10 00:00:00.000',
        'emotion': '매우 좋음', // 예전 이름 = 매우 높음
      });
      expect(r.energy, 5.0);
      expect(r.mood, isNull);
    });
  });

  group('EnergyScale', () {
    test('5단계 이름 → 1~5', () {
      expect(EnergyScale.stepFromEnergyLevel('매우 낮음'), 1);
      expect(EnergyScale.stepFromEnergyLevel('낮음'), 2);
      expect(EnergyScale.stepFromEnergyLevel('보통'), 3);
      expect(EnergyScale.stepFromEnergyLevel('높음'), 4);
      expect(EnergyScale.stepFromEnergyLevel('매우 높음'), 5);
    });

    test('1~10점 → 5단계 구간 (2점씩)', () {
      expect(
        [for (var s = 1; s <= 10; s++) EnergyScale.stepFromScore(s)],
        [1, 1, 2, 2, 3, 3, 4, 4, 5, 5],
      );
      expect(
        [for (var s = 1; s <= 10; s++) EnergyScale.energyLevelFromScore(s)],
        [
          '매우 낮음',
          '매우 낮음',
          '낮음',
          '낮음',
          '보통',
          '보통',
          '높음',
          '높음',
          '매우 높음',
          '매우 높음',
        ],
      );
    });

    test('범위 밖 점수는 끝 단계로 맞춘다', () {
      expect(EnergyScale.stepFromScore(0), 1);
      expect(EnergyScale.stepFromScore(11), 5);
    });

    test('단계 이름과 단계 번호가 서로 맞는다', () {
      for (var i = 0; i < EnergyScale.stepLabels.length; i++) {
        expect(
          EnergyScale.stepFromEnergyLevel(EnergyScale.stepLabels[i]),
          i + 1,
        );
      }
    });
  });
}
