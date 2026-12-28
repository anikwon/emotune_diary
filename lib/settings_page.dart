import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ai_mood_service.dart';
import 'privacy_notice.dart';

/// 설정 화면: AI 자동 분석 안내 + 데이터 처리 안내
///
/// 사용자가 직접 API 키를 입력하는 칸은 두지 않습니다. 분석은 항상 EmoTune 서버를 거칩니다.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  /// 브라우저로 개인정보처리방침 페이지를 엽니다.
  Future<void> _openPrivacyPolicy(BuildContext context) async {
    var opened = false;
    try {
      opened = await launchUrl(
        PrivacyNotice.policyUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint('Open privacy policy error: $e');
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('브라우저를 열 수 없습니다. 주소: ${PrivacyNotice.policyUri}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.grey.shade500,
        foregroundColor: Colors.white,
        title: const Text('설정'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'AI 자동 분석',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            '일기 본문을 AI(${AiMoodService.model})가 읽고 에너지·기분을 '
            '각각 1~10 점수로 기록합니다. EmoTune 분석 서버를 통해 무료로 제공되며, '
            '별도로 입력할 키는 없습니다.',
            style: const TextStyle(fontSize: 14, height: 1.5),
          ),
          const SizedBox(height: 24),
          const Text(
            '데이터 처리 안내',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const PrivacyNotice(),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _openPrivacyPolicy(context),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('개인정보처리방침 전문 보기'),
            ),
          ),
        ],
      ),
    );
  }
}
