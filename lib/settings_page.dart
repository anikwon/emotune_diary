import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ai_mood_service.dart';
import 'api_key_store.dart';
import 'privacy_notice.dart';

/// 설정 화면: Anthropic API 키 입력/삭제 + 데이터 처리 안내
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, ApiKeyStore? keyStore}) : _keyStore = keyStore;

  final ApiKeyStore? _keyStore;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final ApiKeyStore _keyStore = widget._keyStore ?? ApiKeyStore();
  final TextEditingController _keyController = TextEditingController();

  /// 브라우저로 개인정보처리방침 페이지를 엽니다.
  Future<void> _openPrivacyPolicy() async {
    var opened = false;
    try {
      opened = await launchUrl(
        PrivacyNotice.policyUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint('Open privacy policy error: $e');
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('브라우저를 열 수 없습니다. 주소: ${PrivacyNotice.policyUri}')),
      );
    }
  }

  /// 현재 저장된 키 (마스킹해서만 표시). null이면 저장된 키 없음
  String? _savedKey;
  bool _loading = true;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _loadKey();
  }

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _loadKey() async {
    final key = await _keyStore.read();
    if (!mounted) return;
    setState(() {
      _savedKey = key;
      _loading = false;
    });
  }

  Future<void> _saveKey() async {
    final input = _keyController.text.trim();
    if (input.isEmpty) {
      _showSnack('API 키를 입력해 주세요.');
      return;
    }
    // 형식만 가볍게 확인 (실제 유효성은 첫 분석 요청 때 확인됨)
    if (!input.startsWith('sk-ant-')) {
      _showSnack('Anthropic API 키는 보통 "sk-ant-"로 시작합니다. 다시 확인해 주세요.');
      return;
    }
    await _keyStore.save(input);
    _keyController.clear();
    await _loadKey();
    _showSnack('API 키를 기기 보안 저장소에 저장했습니다.');
  }

  Future<void> _deleteKey() async {
    await _keyStore.delete();
    await _loadKey();
    _showSnack('API 키를 삭제했습니다.');
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.grey.shade600,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.grey.shade500,
        foregroundColor: Colors.white,
        title: const Text('설정'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'AI 자동 분석',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  '일기 본문을 AI(${AiMoodService.model})가 읽고 에너지·기분을 '
                  '각각 1~10 점수로 기록합니다. 기본으로 EmoTune 분석 서버를 통해 무료로 제공됩니다. '
                  '본인 Anthropic API 키가 있다면 아래에 입력해 그 키로 분석할 수도 있습니다 (선택).',
                  style: const TextStyle(fontSize: 14, height: 1.5),
                ),
                const SizedBox(height: 16),
                // 현재 키 상태
                Row(
                  children: [
                    Icon(
                      _savedKey != null ? Icons.check_circle : Icons.key_off,
                      color: _savedKey != null
                          ? Colors.green.shade600
                          : Colors.grey.shade500,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _savedKey != null
                            ? '저장된 키: ${ApiKeyStore.mask(_savedKey!)}'
                            : '저장된 API 키가 없습니다',
                      ),
                    ),
                    if (_savedKey != null)
                      TextButton(
                        onPressed: _deleteKey,
                        child: const Text('삭제'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _keyController,
                  obscureText: _obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: _savedKey != null ? '새 API 키로 바꾸기' : 'API 키 입력',
                    hintText: 'sk-ant-...',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(
                          _obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: ElevatedButton(
                    onPressed: _saveKey,
                    child: const Text('저장'),
                  ),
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
                    onPressed: _openPrivacyPolicy,
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('개인정보처리방침 전문 보기'),
                  ),
                ),
              ],
            ),
    );
  }
}
