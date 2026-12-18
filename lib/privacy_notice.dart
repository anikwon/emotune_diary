import 'package:flutter/material.dart';

/// 데이터 저장 위치와 AI 전송 범위 안내 (설정 화면·일기 작성 화면 공통)
///
/// [compact]가 true면 일기 작성 화면용 한 줄 요약으로 표시합니다.
/// [moodOnly]가 true면 직접 기록(기분만 AI 분석)용 요약 문구를 씁니다.
class PrivacyNotice extends StatelessWidget {
  const PrivacyNotice({super.key, this.compact = false, this.moodOnly = false});

  final bool compact;
  final bool moodOnly;

  /// 전체 개인정보처리방침 페이지 (GitHub Pages)
  static final Uri policyUri =
      Uri.parse('https://anikwon.github.io/emotune_diary/privacy.html');

  /// 안내 문구 (한곳에서 관리)
  static const String fullText =
      '• 일기와 에너지·기분 기록은 이 기기 안(sqflite DB)에만 저장됩니다.\n'
      '• 일기를 저장할 때 본문이 EmoTune 분석 서버를 거쳐 Anthropic API로 전송되어 '
      '점수를 받아옵니다. 직접 기록은 기분 점수만, AI 자동 기록은 에너지·기분 점수를 받습니다.\n'
      '• EmoTune 서버는 일기 본문을 저장하거나 기록하지 않고, 점수만 돌려줍니다. '
      '서버에는 날짜별 분석 횟수와 대략적인 사용 기기 수 같은 익명 통계만 남습니다.\n'
      '• 설정에 본인 Anthropic API 키를 넣으면 서버를 거치지 않고 그 키로 Anthropic API에 직접 보냅니다.\n'
      '• "기존 일기 기분 분석" 메뉴를 실행하면, 확인 후 기분 값이 없는 일기들의 본문이 전송됩니다.\n'
      '• "의견 보내기"로 보낸 글은 개발자가 읽을 수 있도록 서버에 저장됩니다.\n'
      '• API 키는 기기의 보안 저장소에 따로 보관되며, 백업 파일에 포함되지 않습니다.';

  static const String moodOnlyText =
      '저장할 때 이 일기 본문이 분석 서버를 거쳐 Anthropic API로 전송되어 기분 점수(1~10)를 받아옵니다. '
      '에너지는 직접 고른 값 그대로 저장되며, 서버는 원문을 저장하지 않습니다.';

  static const String compactText =
      '저장할 때 이 일기 본문이 분석 서버를 거쳐 Anthropic API로 전송되어 에너지·기분 점수(1~10)를 받아옵니다. '
      '기록은 기기에만 저장되며, 서버는 원문을 저장하지 않습니다.';

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.blueGrey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.blueGrey.shade100),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline, size: 18, color: Colors.blueGrey.shade600),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              compact ? (moodOnly ? moodOnlyText : compactText) : fullText,
              style: TextStyle(
                fontSize: compact ? 12 : 13,
                height: 1.5,
                color: Colors.blueGrey.shade800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
