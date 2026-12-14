import 'package:emotune_diary/ai_mood_service.dart';
import 'package:emotune_diary/api_key_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// Messages API 응답 모양을 흉내 낸 Map
Map<String, dynamic> response(List<Map<String, dynamic>> content,
        {String stopReason = 'end_turn'}) =>
    {'type': 'message', 'stop_reason': stopReason, 'content': content};

void main() {
  group('AiMoodService.parseResponse (네트워크 없이 응답 해석만 확인)', () {
    test('정상 JSON에서 에너지/기분을 꺼낸다', () {
      final r = AiMoodService.parseResponse(response([
        {'type': 'text', 'text': '{"energy": 7, "mood": 3}'},
      ]));
      expect(r.energy, 7);
      expect(r.mood, 3);
    });

    test('앞에 thinking 블록이 있어도 text 블록을 찾아 읽는다', () {
      final r = AiMoodService.parseResponse(response([
        {'type': 'thinking', 'thinking': '', 'signature': 'abc'},
        {'type': 'text', 'text': '{"energy": 1, "mood": 10}'},
      ]));
      expect(r.energy, 1);
      expect(r.mood, 10);
    });

    test('범위를 벗어나거나 정수가 아니면 실패', () {
      for (final text in [
        '{"energy": 0, "mood": 5}',
        '{"energy": 5, "mood": 11}',
        '{"energy": 5.5, "mood": 5}',
        '{"energy": "5", "mood": 5}',
        '{"energy": 5}',
      ]) {
        expect(
          () => AiMoodService.parseResponse(response([
            {'type': 'text', 'text': text},
          ])),
          throwsA(isA<AiAnalysisException>()),
          reason: text,
        );
      }
    });

    test('JSON이 아니면 실패', () {
      expect(
        () => AiMoodService.parseResponse(response([
          {'type': 'text', 'text': '에너지는 7점입니다'},
        ])),
        throwsA(isA<AiAnalysisException>()),
      );
    });

    test('refusal / max_tokens 종료는 실패로 처리', () {
      for (final reason in ['refusal', 'max_tokens']) {
        expect(
          () => AiMoodService.parseResponse(response(
            [
              {'type': 'text', 'text': '{"energy": 5, "mood": 5}'},
            ],
            stopReason: reason,
          )),
          throwsA(isA<AiAnalysisException>()),
          reason: reason,
        );
      }
    });
  });

  group('분석 경로', () {
    test('본인 키가 없고 서버 주소 없이 빌드하면 안내 문구로 실패 (전송 없음)', () async {
      final service = AiMoodService(keyStore: _NoKeyStore());
      await expectLater(
        service.analyze('오늘은 기분이 좋았다'),
        throwsA(isA<AiAnalysisException>().having(
            (e) => e.message, 'message', contains('서버가 설정되지 않았습니다'))),
      );
    });
  });
}

/// 저장된 본인 키가 없는 상태
class _NoKeyStore extends ApiKeyStore {
  @override
  Future<String?> read() async => null;
}
