import 'energy_scale.dart';
import 'mood_analyzer.dart';

/// 그래프용 날짜별 집계 로직.
///
/// UI·DB와 분리된 순수 Dart 코드라서 단위 테스트가 가능합니다.
/// (test/daily_aggregator_test.dart)
///
/// 처리 순서
/// 1) DB 행을 [ScoreRecord]로 변환 (에너지·기분 모두 5단계(1~5) 척도로 통일)
/// 2) 같은 날짜(연·월·일)끼리 묶음 — 시각은 무시
/// 3) 날짜별로 에너지 평균, 기분 평균을 각각 산술평균으로 계산
/// 4) [movingAverage]로 에너지·기분 각각의 7일 이동평균을 계산
///
/// 에너지(본인이 직접 고른 그 순간의 활력)와 기분(AI가 일기 글에서 추정한 감정)은
/// 서로 다른 것을 다른 방식으로 잰 값이라 둘을 섞어 평균내지 않습니다.
/// 평균은 항상 같은 항목끼리만 냅니다.
class DailyAggregator {
  DailyAggregator._();

  /// [records]를 날짜별로 묶어 평균을 낸 뒤, 날짜 오름차순으로 돌려줍니다.
  ///
  /// [from]~[to] 범위(양 끝 날짜 포함, 시각 무시) 밖의 기록은 제외합니다.
  /// 기록이 하나도 없는 날짜는 결과에 넣지 않습니다.
  /// 입력 리스트는 변경하지 않습니다.
  static List<DailyPoint> aggregate(
    List<ScoreRecord> records, {
    required DateTime from,
    required DateTime to,
  }) {
    final start = dateOnly(from);
    final end = dateOnly(to);

    // 날짜별로 값을 모아 둘 바구니
    final energyByDay = <DateTime, List<double>>{};
    final moodByDay = <DateTime, List<double>>{};
    final days = <DateTime>{};

    for (final r in records) {
      final day = dateOnly(r.date);
      if (day.isBefore(start) || day.isAfter(end)) continue;

      days.add(day);
      if (r.energy != null) {
        energyByDay.putIfAbsent(day, () => []).add(r.energy!);
      }
      if (r.mood != null) {
        moodByDay.putIfAbsent(day, () => []).add(r.mood!);
      }
    }

    final sortedDays = days.toList()..sort();

    return [
      for (final day in sortedDays)
        DailyPoint(
          date: day,
          energy: _mean(energyByDay[day]),
          mood: _mean(moodByDay[day]),
        ),
    ];
  }

  /// 에너지·기분 각각의 이동평균 (기본 7일).
  ///
  /// [daily]는 [aggregate] 결과(날짜별 값)입니다. 각 날짜 d에 대해
  /// 'd를 포함한 최근 [windowDays]일'(d-6 ~ d) 안에 있는 같은 항목의 날짜별 값을
  /// 산술평균합니다.
  ///
  /// - 그날 그 항목 기록이 없으면 그 항목 이동평균도 null입니다
  ///   (기록이 없는 날까지 선을 만들어내지 않도록)
  /// - 기록이 없는 날은 계산에서 빠질 뿐 0으로 치지 않습니다
  ///   (예: 7일 중 3일만 기록 → 그 3일의 평균)
  /// - 그래프 범위 첫날도 그 이전 6일의 기록을 반영하려면, [daily]를
  ///   범위보다 6일 앞에서부터 집계해 넘겨야 합니다.
  static List<DailyPoint> movingAverage(
    List<DailyPoint> daily, {
    int windowDays = 7,
  }) {
    final sorted = [...daily]..sort((a, b) => a.date.compareTo(b.date));

    double? windowMean(DateTime day, double? Function(DailyPoint) valueOf) {
      final values = <double>[];
      for (final p in sorted) {
        final gap = _daysBetween(p.date, day); // p가 day보다 며칠 전인지
        if (gap < 0 || gap >= windowDays) continue;
        final v = valueOf(p);
        if (v != null) values.add(v);
      }
      return _mean(values);
    }

    return [
      for (final p in sorted)
        DailyPoint(
          date: p.date,
          energy: p.energy == null ? null : windowMean(p.date, (x) => x.energy),
          mood: p.mood == null ? null : windowMean(p.date, (x) => x.mood),
        ),
    ];
  }

  /// [from]에서 [to]까지 날짜 차이(일). 서머타임 등으로 하루가 23/25시간이어도 정확하도록 반올림
  static int _daysBetween(DateTime from, DateTime to) =>
      (dateOnly(to).difference(dateOnly(from)).inHours / 24).round();

  /// 시각을 버리고 날짜만 남김.
  ///
  /// DB에는 'UTC 자정'과 '로컬 시각'이 섞여 저장되어 있을 수 있어서,
  /// 시간대 변환 없이 저장된 연·월·일 숫자를 그대로 사용합니다.
  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// 산술평균. 값이 없으면 null
  static double? _mean(List<double>? values) {
    if (values == null || values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }
}

/// 집계에 쓰는 기록 한 건 (5단계 척도: 1 매우 낮음 ~ 5 매우 높음)
class ScoreRecord {
  const ScoreRecord({required this.date, this.energy, this.mood});

  /// diaries 테이블의 한 행을 5단계 척도 기록으로 변환합니다.
  ///
  /// 직접 고른 5단계 에너지와 AI가 매긴 1~10점을 같은 그래프에 그리기 위해
  /// 모두 5단계로 맞춥니다. (1~10점을 1~10 그대로 쓰면, 직접 고른 '매우 높음'은
  /// 10인데 AI 점수는 중간값 위주라 같은 상태도 서로 달라 보이기 때문)
  ///
  /// - 에너지: energy 컬럼(AI 자동 기록, 1~10점)이 있으면 5단계로 변환,
  ///           없으면(직접 기록) 사용자가 고른 5단계 이름(emotion)을 그대로 사용.
  ///           에너지 미기록(PC 일기에서 자동으로 만든 일기)이면 null
  /// - 기분:   mood 컬럼(AI 점수 1~10)을 5단계로 변환. 없으면 null
  factory ScoreRecord.fromRow(Map<String, Object?> row) {
    final energy = row['energy'];
    final mood = row['mood'];
    final emotion = row['emotion'];

    return ScoreRecord(
      date: DateTime.parse(row['date'].toString()),
      energy: energy is int
          ? EnergyScale.stepFromScore(energy).toDouble()
          : (emotion is String && MoodAnalyzer.isRecorded(emotion)
              ? EnergyScale.stepFromEnergyLevel(emotion).toDouble()
              : null),
      mood: mood is int ? EnergyScale.stepFromScore(mood).toDouble() : null,
    );
  }

  final DateTime date;
  final double? energy;
  final double? mood;
}

/// 하루치 값 (날짜별 평균 또는 이동평균)
class DailyPoint {
  const DailyPoint({required this.date, this.energy, this.mood});

  /// 날짜 (시각은 00:00)
  final DateTime date;

  /// 에너지 (5단계 척도 1~5). 그날 기록이 없으면 null
  final double? energy;

  /// 기분 (5단계 척도 1~5). 그날 기분 값이 없으면 null
  final double? mood;
}
