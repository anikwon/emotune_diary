import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// EmoTune 서버(admin/ 폴더의 Vercel 프로젝트)와 주고받는 기능.
///
/// - AI 기분 분석: 개발자 키를 가진 서버가 대신 Anthropic API를 부름
/// - 피드백 보내기, 후원 완료 알림
///
/// 서버 주소와 앱 공유 값은 코드에 넣지 않고 빌드할 때 넣습니다.
///   flutter run --dart-define-from-file=dart_defines.json
/// (dart_defines.json 은 .gitignore 에 있어 깃허브에 올라가지 않음.
///  형식은 dart_defines.example.json 참고)
///
/// 개인정보: 서버에 보내는 기기 정보는 무작위로 만든 설치 ID뿐이며,
/// 서버는 이것도 해시로만 다룹니다. 일기 본문은 분석에만 쓰이고 저장되지 않습니다.
class EmotuneServer {
  EmotuneServer({http.Client? client, FlutterSecureStorage? storage})
      : _client = client ?? http.Client(),
        _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final http.Client _client;
  final FlutterSecureStorage _storage;

  /// 예: https://emotune-admin.vercel.app
  static const String baseUrl = String.fromEnvironment('EMOTUNE_SERVER_URL');

  /// 서버의 APP_SHARED_SECRET 과 같은 값
  static const String _appSecret = String.fromEnvironment('APP_SHARED_SECRET');

  static const String appVersion = '1.0.8';

  static const Duration _timeout = Duration(seconds: 40);

  /// 빌드할 때 서버 주소를 넣었는지
  static bool get isConfigured => baseUrl.isNotEmpty;

  static const _kInstallId = 'install_id';

  /// 이 설치본을 구분하는 무작위 ID. 처음 한 번 만들어 보안 저장소에 둡니다.
  /// (사람·기기 정보와 무관한 값이라 서버도 누구인지 알 수 없음)
  Future<String> installId() async {
    final saved = await _storage.read(key: _kInstallId);
    if (saved != null && saved.length >= 8) return saved;
    final random = Random.secure();
    final id = List.generate(16, (_) => random.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    await _storage.write(key: _kInstallId, value: id);
    return id;
  }

  /// 설치 ID 삭제 (모든 데이터 삭제 때 사용). 다음 요청부터 새 ID를 만듭니다.
  Future<void> forgetInstallId() => _storage.delete(key: _kInstallId);

  /// 서버에 JSON을 보내고 응답을 돌려줍니다.
  /// 실패하면 화면에 그대로 보여 줄 수 있는 메시지를 담은 [EmotuneServerException].
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, Object?> body,
  ) async {
    if (!isConfigured) {
      throw const EmotuneServerException('AI 분석 서버가 설정되지 않은 빌드입니다.');
    }
    final payload = {...body, 'installId': await installId(), 'appVersion': appVersion};

    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$baseUrl$path'),
            headers: {
              'content-type': 'application/json; charset=utf-8',
              if (_appSecret.isNotEmpty) 'x-emotune-app': _appSecret,
            },
            body: jsonEncode(payload),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const EmotuneServerException('응답 시간이 초과되었습니다. 잠시 후 다시 시도해 주세요.');
    } on SocketException {
      throw const EmotuneServerException('인터넷에 연결할 수 없습니다. 네트워크를 확인해 주세요.');
    } on http.ClientException {
      throw const EmotuneServerException('서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.');
    }

    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      decoded = null;
    }
    final json = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};

    if (response.statusCode != 200) {
      // 서버는 실패 이유를 한국어 문구로 보내 줌
      final message = json['error'];
      throw EmotuneServerException(
        message is String && message.isNotEmpty
            ? message
            : '서버 오류입니다(${response.statusCode}). 잠시 후 다시 시도해 주세요.',
      );
    }
    return json;
  }

  /// 피드백 보내기
  Future<void> sendFeedback(String message) =>
      post('/api/feedback', {'message': message.trim()});

  /// 후원 완료 알림 (실패해도 사용자 흐름은 막지 않음)
  /// [purchaseToken]은 플레이 영수증(구매 토큰). 서버가 이걸로 실제 결제인지 확인합니다.
  Future<void> reportDonation(String productId, {String? purchaseToken}) async {
    try {
      await post('/api/donation', {
        'productId': productId,
        if (purchaseToken != null && purchaseToken.isNotEmpty) 'purchaseToken': purchaseToken,
      });
    } on EmotuneServerException {
      // 통계용 알림이라 실패해도 무시
    }
  }
}

/// 화면에 그대로 보여 줄 수 있는 메시지를 가진 서버 통신 실패
class EmotuneServerException implements Exception {
  const EmotuneServerException(this.message);

  final String message;

  @override
  String toString() => message;
}
