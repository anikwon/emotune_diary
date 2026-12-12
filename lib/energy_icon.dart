import 'package:flutter/material.dart';

import 'mood_analyzer.dart';

/// 5단계 에너지 → 가로로 눕힌 배터리 아이콘 (일기 카드·선택 창·수정 창 공통)
class EnergyIcon extends StatelessWidget {
  const EnergyIcon(this.emotion, {super.key, this.size = 24});

  /// 5단계 에너지 이름 (예전 이름 '매우 좋음' 등도 인식)
  final String emotion;
  final double size;

  // 에너지 수준 → 배터리 아이콘.
  // 칸 수를 1·2·3·5·가득으로 건너뛰어 작은 크기에서도 구분되게 함
  static IconData iconOf(String emotion) {
    switch (MoodAnalyzer.normalizeEmotion(emotion)) {
      case '매우 높음':
        return Icons.battery_full;
      case '높음':
        return Icons.battery_5_bar;
      case '보통':
        return Icons.battery_3_bar;
      case '낮음':
        return Icons.battery_2_bar;
      case '매우 낮음':
        return Icons.battery_1_bar;
      case MoodAnalyzer.unrecorded:
        return Icons.battery_unknown;
      default:
        return Icons.battery_3_bar;
    }
  }

  // 에너지 수준 → 아이콘 색 (휴대폰 배터리 표시처럼 초록 → 빨강)
  static Color colorOf(String emotion) {
    switch (MoodAnalyzer.normalizeEmotion(emotion)) {
      case '매우 높음':
        return Colors.green.shade700;
      case '높음':
        return Colors.lightGreen.shade600;
      case '보통':
        return Colors.amber.shade700;
      case '낮음':
        return Colors.orange.shade700;
      case '매우 낮음':
        return Colors.red.shade600;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    // 배터리 아이콘은 세로형이라 가로로 눕혀서 표시
    return RotatedBox(
      quarterTurns: 1,
      child: Icon(iconOf(emotion), size: size, color: colorOf(emotion)),
    );
  }
}
