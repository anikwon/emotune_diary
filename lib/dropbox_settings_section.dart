import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dropbox_sync.dart';

/// 설정 화면의 "Scrivener 일기 가져오기 (Dropbox)" 영역.
///
/// 연결 순서: App key 입력 → 'Dropbox 로그인 열기'(브라우저) → 허용 후 보이는 코드를
/// 붙여 넣고 '연결 완료'. 연결되면 앱을 열 때마다 PC에서 쓴 일기를 자동으로 가져옵니다.
class DropboxSettingsSection extends StatefulWidget {
  const DropboxSettingsSection({super.key, DropboxSync? sync}) : _sync = sync;

  final DropboxSync? _sync;

  @override
  State<DropboxSettingsSection> createState() => _DropboxSettingsSectionState();
}

class _DropboxSettingsSectionState extends State<DropboxSettingsSection> {
  late final DropboxSync _sync = widget._sync ?? DropboxSync();
  final _appKeyController = TextEditingController();
  final _codeController = TextEditingController();
  final _pathController = TextEditingController();

  bool _loading = true;
  bool _connected = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _appKeyController.dispose();
    _codeController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final connected = await _sync.isConnected();
    final appKey = await _sync.readAppKey();
    final path = await _sync.readProjectPath();
    if (!mounted) return;
    setState(() {
      _connected = connected;
      _appKeyController.text = appKey ?? '';
      _pathController.text = path;
      _loading = false;
    });
  }

  Future<void> _openLogin() async {
    final key = _appKeyController.text.trim();
    if (key.isEmpty) {
      _showSnack('Dropbox App key를 입력해 주세요.');
      return;
    }
    await _sync.saveProjectPath(_pathController.text);
    final uri = await _sync.beginAuth(key);
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    if (!opened) _showSnack('브라우저를 열지 못했습니다.');
  }

  Future<void> _completeLogin() async {
    if (_codeController.text.trim().isEmpty) {
      _showSnack('Dropbox 화면에 표시된 코드를 붙여 넣어 주세요.');
      return;
    }
    setState(() => _busy = true);
    try {
      await _sync.completeAuth(_codeController.text);
      _codeController.clear();
      if (!mounted) return;
      setState(() => _connected = true);
      _showSnack('Dropbox에 연결했습니다. 앱을 열 때마다 PC 일기를 가져옵니다.');
    } on DropboxSyncException catch (e) {
      _showSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePath() async {
    await _sync.saveProjectPath(_pathController.text);
    _pathController.text = await _sync.readProjectPath();
    _showSnack('경로를 저장했습니다.');
  }

  Future<void> _testFetch() async {
    setState(() => _busy = true);
    try {
      await _sync.saveProjectPath(_pathController.text);
      final entries = await _sync.fetchDiaryEntries();
      if (entries.isEmpty) {
        _showSnack('파일은 찾았지만 "3월 6일, 금요일" 형식의 날짜 줄이 없습니다.');
      } else {
        final dates = entries.keys.toList()..sort();
        final last = dates.last;
        _showSnack('일기 ${entries.length}편을 찾았습니다 '
            '(마지막: ${last.year}년 ${last.month}월 ${last.day}일).');
      }
    } on DropboxSyncException catch (e) {
      _showSnack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    await _sync.disconnect();
    if (!mounted) return;
    setState(() => _connected = false);
    _showSnack('Dropbox 연결을 해제했습니다.');
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.grey.shade600),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'PC 일기 가져오기 (Scrivener · Dropbox)',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          'PC의 Scrivener로 쓴 일기를 Dropbox에서 읽어, 앱에 본문이 비어 있는 날짜에 '
          '채워 넣습니다. 앱에서는 에너지만 기록하면 됩니다. 앱에 이미 쓴 본문은 바꾸지 않습니다. '
          '메뉴의 "PC 일기로 보내기"를 누르면, 앱에서만 쓴 날짜의 일기를 확인 후 PC 일기 파일에 넣습니다.',
          style: TextStyle(fontSize: 14, height: 1.5),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(
              _connected ? Icons.cloud_done : Icons.cloud_off,
              color: _connected ? Colors.green.shade600 : Colors.grey.shade500,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(_connected ? 'Dropbox에 연결됨' : 'Dropbox에 연결되지 않음'),
            ),
            if (_connected)
              TextButton(
                onPressed: _busy ? null : _disconnect,
                child: const Text('연결 해제'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _pathController,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'Dropbox 안의 Scrivener 프로젝트 경로',
            // 예시가 진한 글자로 보이면 이미 입력된 값으로 착각하므로 흐리게 + '예:'
            hintText: '예: ${DropboxSync.examplePath}',
            hintStyle: TextStyle(color: Colors.grey.shade400),
            border: const OutlineInputBorder(),
          ),
        ),
        if (_connected) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _busy ? null : _savePath,
                child: const Text('경로 저장'),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _busy ? null : _testFetch,
                child: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('일기 파일 확인'),
              ),
            ],
          ),
        ] else ...[
          const SizedBox(height: 12),
          Text(
            '처음 한 번만 설정합니다.\n'
            '1. dropbox.com/developers/apps 에서 "Create app" → Scoped access, '
            'Full Dropbox 선택 (Scrivener 폴더를 읽으려면 필요)\n'
            '2. Permissions 탭에서 files.metadata.read, files.content.read, '
            'files.content.write 체크 후 Submit\n'
            '3. Settings 탭의 App key를 아래에 입력하고 "Dropbox 로그인 열기"\n'
            '4. 브라우저에서 허용한 뒤 표시되는 코드를 복사해 붙여 넣고 "연결 완료"',
            style: TextStyle(
                fontSize: 13, height: 1.5, color: Colors.grey.shade700),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _appKeyController,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Dropbox App key',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton(
              onPressed: _busy ? null : _openLogin,
              child: const Text('Dropbox 로그인 열기'),
            ),
          ),
          // 브라우저에 다녀오는 사이 앱이 다시 시작돼도 이어서 입력할 수 있도록 항상 표시
          ...[
            const SizedBox(height: 8),
            TextField(
              controller: _codeController,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Dropbox가 보여 준 코드',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton(
                onPressed: _busy ? null : _completeLogin,
                child: const Text('연결 완료'),
              ),
            ),
          ],
        ],
      ],
    );
  }
}
