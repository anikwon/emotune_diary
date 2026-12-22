import 'dart:convert';

import 'package:http/http.dart' as http;

import 'emotune_server.dart';
import 'energy_scale.dart';

/// 일기 본문을 분석해 에너지/기분 점수(1~10)를 받아오는 서비스.
///
/// 분석 경로
/// - 항상 EmoTune 서버([EmotuneServer])를 거칩니다. 서버가 개발자 키로 Anthropic API를 부릅니다.
/// - 앱에는 Anthropic API 키를 넣지 않습니다. 사용자가 직접 키를 입력하는 경로도 없습니다.
///
/// 개인정보 관련 동작
/// - 이 클래스의 [analyze]를 호출할 때만 일기 본문이 외부로 전송됩니다.
/// - 응답으로 받은 숫자 두 개만 기기 내부 DB에 저장하며, EmoTune 서버도
///   일기 원문을 저장하지 않습니다.
class AiMoodService {
  AiMoodService({
    http.Client? client,
    EmotuneServer? server,
  }) : _server = server ?? EmotuneServer(client: client);

  final EmotuneServer _server;

  /// 서버가 사용하는 모델 (설정 화면 안내 문구에 쓰입니다)
  static const String model = 'claude-haiku-5-5';

  /// 일기 본문을 분석해 에너지/기분 점수를 돌려줍니다.
  ///
  /// 실패하면 화면에 그대로 보여줄 수 있는 한국어 메시지를 담은
  /// [AiAnalysisException]을 던집니다.
  Future<AiMoodResult> analyze(String diaryText) async {
    final text = diaryText.trim();
    if (text.isEmpty) {
      throw const AiAnalysisException('분석할 일기 내용이 없습니다.');
    }

    if (!EmotuneServer.isConfigured) {
      throw const AiAnalysisException('AI 분석 서버가 설정되지 않은 빌드입니다.');
    }
    final Map<String, dynamic> json;
    try {
      json = await _server.post('/api/mood', {'text': text});
    } on EmotuneServerException catch (e) {
      throw AiAnalysisException(e.message);
    }
    final energy = json['energy'];
    final mood = json['mood'];
    if (!EnergyScale.isValidScore(energy) || !EnergyScale.isValidScore(mood)) {
      throw const AiAnalysisException('AI 응답 형식이 올바르지 않습니다.');
    }
    return AiMoodResult(energy: energy as int, mood: mood as int);
  }

  /// Messages API 응답(JSON)에서 점수를 꺼내 검증합니다.
  ///
  /// 네트워크와 무관한 순수 함수라 단위 테스트로 확인할 수 있습니다.
  static AiMoodResult parseResponse(Map<String, dynamic> body) {
    // 1) 정상 종료가 아닌 경우를 먼저 걸러냄
    switch (body['stop_reason']) {
      case 'refusal':
        throw const AiAnalysisException('AI가 이 일기의 분석을 거절했습니다. 직접 기록해 주세요.');
      case 'max_tokens':
        throw const AiAnalysisException('AI 응답이 중간에 끊겼습니다. 다시 시도해 주세요.');
    }

    // 2) content 배열에서 text 블록만 모음
    //    (응답 앞부분에 thinking 블록이 올 수 있으므로 위치가 아니라 type으로 찾음)
    final content = body['content'];
    final text = content is List
        ? content
            .whereType<Map>()
            .where((b) => b['type'] == 'text')
            .map((b) => b['text'])
            .whereType<String>()
            .join()
        : '';

    // 3) JSON 파싱 후 1~10 정수인지 검사
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw const AiAnalysisException('AI 응답 형식이 올바르지 않습니다.');
    }
    if (json is! Map) {
      throw const AiAnalysisException('AI 응답 형식이 올바르지 않습니다.');
    }

    final energy = json['energy'];
    final mood = json['mood'];
    if (!EnergyScale.isValidScore(energy) || !EnergyScale.isValidScore(mood)) {
      throw const AiAnalysisException('AI가 1~10 범위를 벗어난 값을 반환했습니다.');
    }
    return AiMoodResult(energy: energy as int, mood: mood as int);
  }
}

/// AI 분석 결과 (각 1~10 정수)
class AiMoodResult {
  const AiMoodResult({required this.energy, required this.mood});

  final int energy;
  final int mood;
}

/// 화면에 그대로 보여줄 수 있는 메시지를 가진 분석 실패 예외
class AiAnalysisException implements Exception {
  const AiAnalysisException(this.message);

  final String message;

  @override
  String toString() => message;
}
