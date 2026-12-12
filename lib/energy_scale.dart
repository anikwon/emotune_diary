import 'mood_analyzer.dart';

/// 에너지·기분 척도 변환 규칙.
///
/// 이 앱에는 두 가지 척도가 공존합니다.
///
/// - 5단계: 사용자가 직접 고르는 에너지 (매우 낮음 ~ 매우 높음)
/// - 1~10점: AI가 일기 본문을 읽고 매기는 점수 (기분, 그리고 AI 자동 기록의 에너지)
///
/// DB에는 각자 원래 척도로 저장하고, 그래프·달력 아이콘·변동 경고처럼
/// 둘을 함께 보여줄 때는 모두 5단계(1~5)로 맞춥니다.
/// 1~10점을 5단계로 바꿀 때는 아래 [stepFromScore]의 구간을 씁니다.
///
///   1~10점 :  1-2  |  3-4  |  5-6  |  7-8  |  9-10
///   5단계  :   1   |   2   |   3   |   4   |   5
///   이름   : 매우 낮음 | 낮음 | 보통 | 높음 | 매우 높음
class EnergyScale {
  EnergyScale._();

  /// AI 점수의 최솟값/최댓값
  static const int minScore = 1;
  static const int maxScore = 10;

  /// 5단계 값의 최솟값/최댓값 (그래프 세로축)
  static const int minStep = 1;
  static const int maxStep = 5;

  /// 5단계 이름 (단계 1 → 5 순서)
  static const List<String> stepLabels = [
    '매우 낮음',
    '낮음',
    '보통',
    '높음',
    '매우 높음',
  ];

  /// 5단계 에너지 이름 → 1~5 (예전 이름 '매우 좋음' 등도 인식, 모르는 이름은 보통=3)
  static int stepFromEnergyLevel(String emotion) =>
      MoodAnalyzer.levelFromEmotion(emotion) + 3; // -2~+2 → 1~5

  /// 1~10점 → 1~5 (1-2→1, 3-4→2, 5-6→3, 7-8→4, 9-10→5)
  static int stepFromScore(int score) =>
      (score.clamp(minScore, maxScore) + 1) ~/ 2;

  /// 1~10점 → 5단계 이름
  static String energyLevelFromScore(int score) =>
      stepLabels[stepFromScore(score) - 1];

  /// 1~10 범위의 정수인지 확인
  static bool isValidScore(Object? value) =>
      value is int && value >= minScore && value <= maxScore;
}

/// 기록을 어떤 방식으로 입력했는지 (DB의 source 컬럼 값)
class EntrySource {
  EntrySource._();

  /// 사용자가 5단계 에너지를 직접 선택 (기분은 API 키가 있으면 AI가 본문으로 판단)
  static const String manual = 'manual';

  /// 일기 본문을 AI가 분석해 에너지/기분 1~10 값을 모두 자동 저장
  static const String ai = 'ai';
}
