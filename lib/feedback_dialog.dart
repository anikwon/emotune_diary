import 'package:flutter/material.dart';

import 'emotune_server.dart';

/// 개발자에게 의견 보내기. 보낸 글은 관리자 페이지에서 볼 수 있습니다.
class FeedbackDialog extends StatefulWidget {
  const FeedbackDialog({super.key, this.server});

  /// 테스트에서 가짜 서버를 넣을 때 사용
  final EmotuneServer? server;

  @override
  State<FeedbackDialog> createState() => _FeedbackDialogState();
}

class _FeedbackDialogState extends State<FeedbackDialog> {
  static const int _maxChars = 2000; // 서버 한도와 같음

  final _controller = TextEditingController();
  late final EmotuneServer _server = widget.server ?? EmotuneServer();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_controller.text.trim().isEmpty) {
      setState(() => _error = '보낼 내용을 적어 주세요.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await _server.sendFeedback(_controller.text);
      if (!mounted) return;
      Navigator.pop(context, true);
    } on EmotuneServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('의견 보내기'),
      // 키보드가 올라와도 넘치지 않도록 스크롤 가능하게
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '불편한 점, 바라는 기능, 고마운 점 무엇이든 적어 주세요. '
              '보낸 글은 개발자만 읽으며, 일기 내용이나 기기 정보는 함께 보내지 않습니다.',
              style: TextStyle(
                  fontSize: 13, color: Colors.grey.shade700, height: 1.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              maxLines: 6,
              minLines: 3,
              maxLength: _maxChars,
              enabled: !_sending,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                hintText: '예: 그래프에서 한 달씩 보고 싶어요',
                // 실제 입력한 글과 헷갈리지 않도록 예시 문구는 흐리게
                hintStyle: TextStyle(
                  color: Colors.grey.shade400,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
            if (_error != null)
              Text(_error!,
                  style: TextStyle(color: Colors.red.shade700, fontSize: 13)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context, false),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _sending ? null : _send,
          child: _sending
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('보내기'),
        ),
      ],
    );
  }
}
