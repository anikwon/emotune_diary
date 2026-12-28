import 'dart:math' as math;

/// 에너지 수준 변동 감지 로직.
///
/// UI와 분리된 순수 Dart 코드라서 단위 테스트가 가능합니다.
///
/// 에너지 수준 값은 -2(매우 낮음) ~ +2(매우 높음) 정수로 변환해서 계산합니다.
/// 판단 기준은 "가장 최근 기록"이며, 아래 세 규칙 중 하나 이상 해당하면 경고가 됩니다.
///
/// 1) 급변(severe): 직전 기록과 3단계 이상 차이가 나고, 두 기록 간격이 3일 이내
///    (간격이 3일을 넘으면 급변이 아니라 편차(caution)로만 처리)
/// 2) 편차(caution): 최근 기록 이전 최대 7개 기록의 평균·표준편차 대비 z-score 절댓값이 2 이상
///    (기록이 5개 미만이면 이 규칙은 건너뜀)
/// 3) 추세(caution): 최근 3개 기록이 모두 간격 3일 이내이고 같은 방향으로 계속 변했으며, 총 변화량이 3단계 이상
///
/// 경고는 "최근 3일 이내에 발생한 기록"에 대해서만 활성화됩니다.
/// 3일이 지나 새 기록이 없으면 자동 해제됩니다.
///
/// 주의: 아래 임계값은 경험적으로 정한 휴리스틱이며, 임상적으로 검증된 기준이 아닙니다.
class MoodAnalyzer {
  MoodAnalyzer._();

  /// 이 기간(일) 밖의 기록은 분석에서 제외
  static const int lookbackDays = 30;

  /// 기준선(baseline)으로 사용할 최대 기록 개수 (최근 기록 직전 기준)
  static const int baselineSize = 7;

  /// 편차 규칙을 적용하기 위한 최소 기준선 개수
  static const int minBaselineSize = 5;

  /// 기록 간격이 이 값(일)을 넘으면 "연속된 변화"로 보지 않음
  static const int maxGapDays = 3;

  /// 급변으로 판단하는 단계 차이
  static const int jumpThreshold = 3;

  /// 편차 규칙의 z-score 임계값
  static const double zThreshold = 2.0;

  /// 표준편차가 너무 작을 때(기록이 거의 같을 때) 과민 반응을 막는 하한값
  static const double minStdDev = 0.5;

  /// 추세 규칙에서 보는 연속 기록 개수
  static const int trendLength = 3;

  /// 추세 규칙에서 필요한 총 변화량(단계)
  static const int trendMinChange = 3;

  /// 가장 최근 기록이 이 값(일) 이내일 때만 경고를 표시
  static const int alertActiveDays = 3;

  /// 에너지 수준 선택지 (높은 것부터, 화면 표시 순서)
  static const List<String> energyLevels = [
    '매우 높음',
    '높음',
    '보통',
    '낮음',
    '매우 낮음',
  ];

  /// 에너지를 아직 고르지 않은 기록 (예전 PC 일기 가져오기로 만든 일기 등).
  /// 변동 경고·그래프에서는 빼고, 사용자가 카드를 눌러 에너지를 고르면 바뀝니다.
  static const String unrecorded = '미기록';

  /// 에너지가 기록된 값인지 (미기록이 아닌지)
  static bool isRecorded(String emotion) => emotion != unrecorded;

  /// 이전 버전에서 저장된 기분 이름 → 새 에너지 수준 이름
  static const Map<String, String> legacyLabels = {
    '매우 좋음': '매우 높음',
    '좋음': '높음',
    '나쁨': '낮음',
    '매우 나쁨': '매우 낮음',
  };

  /// 예전 이름이면 새 이름으로 바꾸고, 아니면 그대로 반환
  static String normalizeEmotion(String emotion) =>
      legacyLabels[emotion] ?? emotion;

  /// 에너지 수준 문자열을 -2 ~ +2 값으로 변환 (예전 이름도 인식)
  static int levelFromEmotion(String emotion) {
    switch (normalizeEmotion(emotion)) {
      case '매우 높음':
        return 2;
      case '높음':
        return 1;
      case '보통':
        return 0;
      case '낮음':
        return -1;
      case '매우 낮음':
        return -2;
      default:
        return 0;
    }
  }

  /// 기록 목록을 분석해서 경고 상태를 돌려줍니다.
  ///
  /// [input]은 순서가 정해져 있지 않아도 됩니다. 원본 리스트는 변경하지 않습니다.
  /// [asOf]는 테스트용 기준 시각이며, 생략하면 현재 시각을 사용합니다.
  static MoodAlert evaluate(List<MoodRecord> input, {DateTime? asOf}) {
    final now = asOf ?? DateTime.now();

    final records = input
        .where((r) =>
            !r.date.isAfter(now) &&
            now.difference(r.date).inDays <= lookbackDays)
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));

    if (records.length < 2) return MoodAlert.none;

    final latest = records.last;

    // 최근 기록이 오래됐으면 경고를 띄우지 않음 (자동 해제)
    if (_daysBetween(latest.date, now) > alertActiveDays) return MoodAlert.none;

    final prev = records[records.length - 2];
    final baselineStart = math.max(0, records.length - 1 - baselineSize);
    final baseline = records.sublist(baselineStart, records.length - 1);

    final reasons = <String>[];
    var level = MoodAlertLevel.none;

    void raise(MoodAlertLevel l, String message) {
      reasons.add(message);
      if (l.index > level.index) level = l;
    }

    // 방향 판단에 쓸 값. 직전 대비 변화가 없으면 기준선 평균 대비 변화를 사용
    final diff = latest.level - prev.level;
    double signal = diff.toDouble();

    // 1) 급변 규칙
    if (diff.abs() >= jumpThreshold) {
      final gap = _daysBetween(prev.date, latest.date);
      if (gap <= maxGapDays) {
        raise(MoodAlertLevel.severe, '직전 기록보다 ${diff.abs()}단계 급격히 변했습니다');
      } else {
        raise(MoodAlertLevel.caution,
            '직전 기록과 ${diff.abs()}단계 차이가 있으나 기록 간격($gap일)이 깁니다');
      }
    }

    // 2) 편차 규칙 (기준선 대비 z-score)
    if (baseline.length >= minBaselineSize) {
      final mean = baseline.map((r) => r.level).reduce((a, b) => a + b) /
          baseline.length;
      final variance = baseline.map((r) {
            final d = r.level - mean;
            return d * d;
          }).reduce((a, b) => a + b) /
          baseline.length;
      final sd = math.max(math.sqrt(variance), minStdDev);
      final shift = latest.level - mean;
      final z = shift / sd;

      if (signal == 0) signal = shift;

      if (z.abs() >= zThreshold) {
        raise(MoodAlertLevel.caution,
            '최근 에너지 수준 평균(${mean.toStringAsFixed(1)})에서 크게 벗어났습니다');
      }
    }

    // 3) 추세 규칙 (연속 같은 방향 변화)
    if (records.length >= trendLength) {
      final tail = records.sublist(records.length - trendLength);
      var consistent = true;
      int? direction;

      for (var i = 1; i < tail.length; i++) {
        final d = tail[i].level - tail[i - 1].level;
        if (d == 0 ||
            _daysBetween(tail[i - 1].date, tail[i].date) > maxGapDays) {
          consistent = false;
          break;
        }
        final s = d.sign;
        if (direction == null) {
          direction = s;
        } else if (direction != s) {
          consistent = false;
          break;
        }
      }

      final total = tail.last.level - tail.first.level;
      if (consistent && total.abs() >= trendMinChange) {
        raise(
          MoodAlertLevel.caution,
          total < 0
              ? '$trendLength회 연속 에너지 수준이 떨어지고 있습니다'
              : '$trendLength회 연속 에너지 수준이 올라가고 있습니다',
        );
      }
    }

    if (level == MoodAlertLevel.none) return MoodAlert.none;

    final MoodDirection moodDirection;
    if (signal > 0) {
      moodDirection = MoodDirection.up;
    } else if (signal < 0) {
      moodDirection = MoodDirection.down;
    } else {
      moodDirection = MoodDirection.none;
    }

    return MoodAlert(
      level: level,
      direction: moodDirection,
      reasons: List.unmodifiable(reasons),
    );
  }

  /// 날짜 단위(시각 무시) 차이를 일수로 계산
  static int _daysBetween(DateTime a, DateTime b) {
    final da = DateTime.utc(a.year, a.month, a.day);
    final db = DateTime.utc(b.year, b.month, b.day);
    return db.difference(da).inDays.abs();
  }
}

enum MoodAlertLevel { none, caution, severe }

enum MoodDirection { up, down, none }

/// 분석 한 건에 해당하는 에너지 수준 기록
class MoodRecord {
  const MoodRecord({required this.date, required this.level});

  factory MoodRecord.fromEmotion({
    required DateTime date,
    required String emotion,
  }) {
    return MoodRecord(
      date: date,
      level: MoodAnalyzer.levelFromEmotion(emotion),
    );
  }

  final DateTime date;

  /// -2 ~ +2
  final int level;
}

/// 분석 결과
class MoodAlert {
  const MoodAlert({
    required this.level,
    required this.direction,
    required this.reasons,
  });

  static const MoodAlert none = MoodAlert(
    level: MoodAlertLevel.none,
    direction: MoodDirection.none,
    reasons: <String>[],
  );

  final MoodAlertLevel level;
  final MoodDirection direction;

  /// 화면에 보여줄 판단 근거 목록
  final List<String> reasons;

  bool get isActive => level != MoodAlertLevel.none;
}
