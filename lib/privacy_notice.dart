import 'package:flutter/material.dart';

/// 데이터 저장 위치와 AI 전송 범위 안내 (설정 화면·일기 작성 화면 공통)
///
/// [compact]가 true면 일기 작성 화면용 한 줄 요약으로 표시합니다.
/// [moodOnly]가 true면 직접 기록(기분만 AI 분석)용 요약 문구를 씁니다.
class PrivacyNotice extends StatelessWidget {
  const PrivacyNotice({super.key, this.compact = false, this.moodOnly = false});

  final bool compact;
  final bool moodOnly;

  /// 안내 문구 (한곳에서 관리)
  static const String fullText =
      '• 일기와 에너지·기분 기록은 이 기기 안(sqflite DB)에만 저장됩니다.\n'
      '• 앱은 일기 원문을 외부 서버에 저장하지 않습니다.\n'
      '• API 키를 입력해 둔 경우에만, 일기를 저장할 때 본문이 Anthropic API로 전송되어 '
      '점수를 받아옵니다. 직접 기록은 기분 점수만, AI 자동 기록은 에너지·기분 점수를 받습니다.\n'
      '• "기존 일기 기분 분석" 메뉴를 실행하면, 확인 후 기분 값이 없는 일기들의 본문이 전송됩니다.\n'
      '• API 키가 없으면 아무것도 전송되지 않으며, 직접 기록은 에너지만 저장됩니다.\n'
      '• Dropbox를 연결하면 PC의 Scrivener 일기 파일을 내려받아 읽습니다. "PC 일기로 보내기"를 확인한 경우에만, 파일에 없는 날짜의 일기를 그 파일에 넣습니다.\n'
      '• API 키와 Dropbox 연결 정보는 기기의 보안 저장소에 따로 보관되며, 백업 파일에 포함되지 않습니다.';

  static const String moodOnlyText =
      '저장할 때 이 일기 본문이 Anthropic API로 전송되어 기분 점수(1~10)를 받아옵니다. '
      '에너지는 직접 고른 값 그대로 저장되며, 앱은 원문을 외부 서버에 저장하지 않습니다.';

  static const String compactText =
      '저장할 때 이 일기 본문이 Anthropic API로 전송되어 에너지·기분 점수(1~10)를 받아옵니다. '
      '기록은 기기에만 저장되며, 앱은 원문을 외부 서버에 저장하지 않습니다.';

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
