import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'scrivener_rtf.dart';

/// Dropbox에 있는 Scrivener 일기 파일을 읽어 오고, 앱에서 쓴 일기를 끼워 넣는 서비스.
///
/// 연결 방식: 사용자가 Dropbox 개발자 사이트에서 만든 앱의 App key로
/// OAuth(PKCE, 리디렉션 없음) 로그인 → Dropbox가 보여 준 코드를 앱에 붙여 넣음.
/// 받은 갱신 토큰은 API 키처럼 기기 보안 저장소에 보관하며 백업 파일에 들어가지 않습니다.
///
/// 일기 파일 찾기: [projectPath]/Files/Data 아래의 content.rtf 중
/// 가장 최근에 수정된 파일을 올해 일기 파일로 봅니다.
/// (폴더 수정 시각은 안의 파일이 바뀌어도 갱신되지 않을 수 있어 파일 시각으로 판단)
///
/// 쓰기: 메뉴의 "PC 일기로 보내기"에서 사용자가 확인했을 때만, 내려받은 그 버전(rev)
/// 위에 덮어씁니다. 그사이 PC에서 파일이 바뀌었으면 Dropbox가 거부하므로 PC 글이
/// 사라지지 않습니다. 이전 버전은 Dropbox 버전 기록에 남습니다.
class DropboxSync {
  DropboxSync({FlutterSecureStorage? storage, http.Client? client})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            ),
        _client = client ?? http.Client();

  final FlutterSecureStorage _storage;
  final http.Client _client;

  /// 경로 입력칸에 보여 줄 예시 (기본값은 없음: 사용자마다 프로젝트 이름이 다름)
  static const String examplePath = '/Apps/Scrivener/내 일기.scriv';

  static const _kAppKey = 'dropbox_app_key';
  static const _kRefreshToken = 'dropbox_refresh_token';
  static const _kVerifier = 'dropbox_pkce_verifier';
  static const _kProjectPath = 'dropbox_scrivener_path';

  static const Duration _timeout = Duration(seconds: 30);

  /// 이 기능에 필요한 Dropbox 권한 (Dropbox 앱의 Permissions 탭에서 켜야 함)
  static const List<String> requiredScopes = [
    'files.metadata.read',
    'files.content.read',
    'files.content.write', // "PC 일기로 보내기"
  ];

  String? _accessToken;
  DateTime? _accessTokenExpiry;

  /// [_accessToken]을 받을 때 쓴 갱신 토큰. 설정 화면(다른 인스턴스)에서 다시 연결해
  /// 갱신 토큰이 바뀌면, 이전 연결의 권한으로 받은 액세스 토큰을 버리기 위해 비교함
  String? _accessTokenRefresh;

  // ---------------------------------------------------------------------------
  // 설정값
  // ---------------------------------------------------------------------------

  Future<String?> readAppKey() => _readTrimmed(_kAppKey);

  Future<bool> isConnected() async => (await _readTrimmed(_kRefreshToken)) != null;

  /// 저장된 Scrivener 프로젝트 경로. 없으면 빈 문자열
  Future<String> readProjectPath() async =>
      (await _readTrimmed(_kProjectPath)) ?? '';

  Future<void> saveProjectPath(String path) {
    var p = path.trim();
    if (p.isNotEmpty && !p.startsWith('/')) p = '/$p';
    while (p.length > 1 && p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    return p.isEmpty
        ? _storage.delete(key: _kProjectPath)
        : _storage.write(key: _kProjectPath, value: p);
  }

  /// 연결 해제 (App key와 경로는 남겨 두어 다시 연결하기 쉽게 함)
  Future<void> disconnect() async {
    await _storage.delete(key: _kRefreshToken);
    await _storage.delete(key: _kVerifier);
    _accessToken = null;
    _accessTokenExpiry = null;
    _accessTokenRefresh = null;
  }

  Future<String?> _readTrimmed(String key) async {
    final v = await _storage.read(key: key);
    if (v == null || v.trim().isEmpty) return null;
    return v.trim();
  }

  // ---------------------------------------------------------------------------
  // 로그인 (PKCE)
  // ---------------------------------------------------------------------------

  /// 로그인 1단계: App key를 저장하고, 브라우저로 열 Dropbox 승인 주소를 만듭니다.
  Future<Uri> beginAuth(String appKey) async {
    final key = appKey.trim();
    final verifier = _randomVerifier();
    await _storage.write(key: _kAppKey, value: key);
    // 브라우저에 다녀오는 사이 앱이 종료될 수 있으므로 보안 저장소에 보관
    await _storage.write(key: _kVerifier, value: verifier);
    final challenge = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    return Uri.https('www.dropbox.com', '/oauth2/authorize', {
      'client_id': key,
      'response_type': 'code',
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'token_access_type': 'offline', // 갱신 토큰 발급 (매번 다시 로그인하지 않도록)
      // 필요한 권한을 명시해 요청. Dropbox 앱에 권한이 켜져 있지 않으면
      // 로그인 화면에서 바로 오류가 나므로 원인을 일찍 알 수 있음
      'scope': requiredScopes.join(' '),
    });
  }

  /// 로그인 2단계: Dropbox 화면에 표시된 코드를 갱신 토큰으로 교환합니다.
  Future<void> completeAuth(String code) async {
    final appKey = await readAppKey();
    final verifier = await _readTrimmed(_kVerifier);
    if (appKey == null || verifier == null) {
      throw const DropboxSyncException('먼저 "Dropbox 로그인 열기"를 눌러 주세요.');
    }
    final body = await _postToken({
      'grant_type': 'authorization_code',
      'code': code.trim(),
      'code_verifier': verifier,
      'client_id': appKey,
    });
    final refresh = body['refresh_token'];
    if (refresh is! String || refresh.isEmpty) {
      throw const DropboxSyncException('Dropbox에서 갱신 토큰을 받지 못했습니다.');
    }
    await _storage.write(key: _kRefreshToken, value: refresh);
    await _storage.delete(key: _kVerifier);
    _setAccessToken(body);
    _accessTokenRefresh = refresh;
  }

  static String _randomVerifier() {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final rnd = Random.secure();
    return List.generate(64, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  Future<Map<String, dynamic>> _postToken(Map<String, String> form) async {
    final http.Response res;
    try {
      res = await _client
          .post(Uri.https('api.dropboxapi.com', '/oauth2/token'), body: form)
          .timeout(_timeout);
    } on TimeoutException {
      throw const DropboxSyncException('Dropbox 응답이 너무 늦습니다.');
    } on SocketException {
      throw const DropboxSyncException('인터넷에 연결되어 있지 않습니다.');
    }
    final body = _decode(res);
    if (res.statusCode != 200) {
      final err = body['error']?.toString() ?? '';
      if (err == 'invalid_grant') {
        throw const DropboxSyncException(
            '코드가 맞지 않거나 만료되었습니다. 로그인부터 다시 해 주세요.',
            invalidGrant: true);
      }
      if (err == 'invalid_client') {
        throw const DropboxSyncException('App key가 올바르지 않습니다.');
      }
      throw DropboxSyncException('Dropbox 인증 오류 (${res.statusCode} $err)');
    }
    return body;
  }

  void _setAccessToken(Map<String, dynamic> body) {
    _accessToken = body['access_token'] as String?;
    final expiresIn = (body['expires_in'] as num?)?.toInt() ?? 3600;
    // 만료 직전 요청이 실패하지 않도록 여유를 둠
    _accessTokenExpiry = DateTime.now().add(Duration(seconds: expiresIn - 120));
  }

  Future<String> _getAccessToken() async {
    final appKey = await readAppKey();
    final refresh = await _readTrimmed(_kRefreshToken);
    if (appKey == null || refresh == null) {
      _accessToken = null;
      throw const DropboxSyncException('설정에서 Dropbox를 먼저 연결해 주세요.');
    }
    if (_accessToken != null &&
        _accessTokenRefresh == refresh &&
        _accessTokenExpiry != null &&
        DateTime.now().isBefore(_accessTokenExpiry!)) {
      return _accessToken!;
    }
    try {
      _setAccessToken(await _postToken({
        'grant_type': 'refresh_token',
        'refresh_token': refresh,
        'client_id': appKey,
      }));
      _accessTokenRefresh = refresh;
    } on DropboxSyncException catch (e) {
      if (e.invalidGrant) {
        // 갱신 토큰이 취소됨(Dropbox에서 앱 연결을 끊은 경우 등)
        throw const DropboxSyncException(
            'Dropbox 연결이 끊어졌습니다. 설정에서 다시 연결해 주세요.');
      }
      rethrow;
    }
    return _accessToken!;
  }

  // ---------------------------------------------------------------------------
  // 일기 파일 읽기
  // ---------------------------------------------------------------------------

  /// 가장 최근 일기 파일을 내려받아 날짜별 본문으로 돌려줍니다.
  Future<Map<DateTime, String>> fetchDiaryEntries() async =>
      (await fetchDiaryFile()).entries;

  /// 가장 최근 일기 파일을 원문(RTF)·버전과 함께 내려받습니다.
  Future<ScrivenerDiaryFile> fetchDiaryFile() async {
    final file = await _findLatestContentRtf();
    final bytes = await _download(file.id);
    // RTF는 7비트 텍스트(한글은 \uN 으로 기록)이므로 latin1로 읽으면 됨.
    // latin1은 바이트와 글자가 1:1이라 다시 올릴 때 원래 바이트가 그대로 보존됨
    final rtf = latin1.decode(bytes);
    return ScrivenerDiaryFile(
      id: file.id,
      rev: file.rev,
      modified: file.modified,
      rtf: rtf,
      entries: ScrivenerRtf.parseDiary(rtf, file.modified),
    );
  }

  /// [file]에 [entries]를 날짜 순서에 맞춰 끼워 넣어 Dropbox에 올립니다.
  ///
  /// [file]을 내려받은 뒤 PC에서 파일이 바뀌었으면 올리지 않고 예외를 던집니다.
  /// 올린 뒤의 날짜별 본문을 돌려줍니다.
  Future<Map<DateTime, String>> appendEntries(
      ScrivenerDiaryFile file, Map<DateTime, String> entries) async {
    if (file.rev.isEmpty) {
      // 버전을 모르면 PC에서 바뀐 내용을 덮어쓸 수 있으므로 올리지 않음
      throw const DropboxSyncException('일기 파일의 버전을 알 수 없어 보내지 않았습니다.');
    }
    final newRtf = ScrivenerRtf.insertEntries(file.rtf, entries, file.modified);
    final token = await _getAccessToken();
    final http.Response res;
    try {
      res = await _client
          .post(
            Uri.https('content.dropboxapi.com', '/2/files/upload'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/octet-stream',
              'Dropbox-API-Arg': jsonEncode({
                'path': file.id,
                // 내려받은 버전일 때만 덮어씀 (아니면 409 conflict)
                'mode': {'.tag': 'update', 'update': file.rev},
                'autorename': false,
                'strict_conflict': true,
              }),
            },
            body: latin1.encode(newRtf),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const DropboxSyncException(
          'Dropbox 응답이 너무 늦습니다. PC 일기 파일에 들어갔는지 확인해 주세요.');
    } on SocketException {
      throw const DropboxSyncException('인터넷에 연결되어 있지 않습니다.');
    }
    if (res.statusCode == 409 && res.body.contains('conflict')) {
      throw const DropboxSyncException(
          '그사이 PC에서 일기 파일이 바뀌어 보내지 않았습니다. 다시 시도해 주세요.');
    }
    _throwIfError(res);
    final body = _decode(res);
    final modified = DateTime.tryParse(
            (body['client_modified'] ?? body['server_modified']) as String? ?? '')
        ?.toLocal();
    return ScrivenerRtf.parseDiary(newRtf, modified ?? DateTime.now());
  }

  Future<_DropboxFile> _findLatestContentRtf() async {
    final projectPath = await readProjectPath();
    if (projectPath.isEmpty) {
      throw const DropboxSyncException(
          '설정에서 Dropbox 안의 Scrivener 프로젝트 경로를 입력해 주세요.');
    }
    final dataPath = '$projectPath/Files/Data';
    _DropboxFile? latest;

    var body = await _rpc('files/list_folder', {
      'path': dataPath,
      'recursive': true,
    });
    while (true) {
      for (final e in (body['entries'] as List? ?? const [])) {
        if (e is! Map || e['.tag'] != 'file') continue;
        if ((e['name'] as String?)?.toLowerCase() != 'content.rtf') continue;
        final modified =
            DateTime.tryParse((e['client_modified'] ?? e['server_modified']) as String? ?? '');
        if (modified == null) continue;
        if (latest == null || modified.isAfter(latest.modified)) {
          latest = _DropboxFile(
              e['id'] as String, e['rev'] as String? ?? '', modified.toLocal());
        }
      }
      if (body['has_more'] != true) break;
      body = await _rpc('files/list_folder/continue', {'cursor': body['cursor']});
    }

    if (latest == null) {
      throw const DropboxSyncException('Scrivener 프로젝트에서 일기 파일(content.rtf)을 찾지 못했습니다.');
    }
    return latest;
  }

  Future<Map<String, dynamic>> _rpc(String endpoint, Map<String, dynamic> args) async {
    final token = await _getAccessToken();
    final http.Response res;
    try {
      res = await _client
          .post(
            Uri.https('api.dropboxapi.com', '/2/$endpoint'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(args),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const DropboxSyncException('Dropbox 응답이 너무 늦습니다.');
    } on SocketException {
      throw const DropboxSyncException('인터넷에 연결되어 있지 않습니다.');
    }
    _throwIfError(res);
    return _decode(res);
  }

  Future<List<int>> _download(String fileId) async {
    final token = await _getAccessToken();
    final http.Response res;
    try {
      res = await _client
          .post(
            Uri.https('content.dropboxapi.com', '/2/files/download'),
            headers: {
              'Authorization': 'Bearer $token',
              // 파일 id는 ASCII뿐이라 HTTP 헤더에 그대로 넣을 수 있음
              'Dropbox-API-Arg': jsonEncode({'path': fileId}),
            },
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const DropboxSyncException('Dropbox 응답이 너무 늦습니다.');
    } on SocketException {
      throw const DropboxSyncException('인터넷에 연결되어 있지 않습니다.');
    }
    _throwIfError(res);
    return res.bodyBytes;
  }

  void _throwIfError(http.Response res) {
    if (res.statusCode == 200) return;
    // 권한 부족: 401 missing_scope(JSON) 또는 400 "does not have the required scope"(문장)
    if ((res.statusCode == 400 || res.statusCode == 401) &&
        res.body.contains('scope')) {
      // 다시 연결한 뒤에는 새 권한의 토큰을 받도록 버림
      _accessToken = null;
      final scope = RegExp(r'files\.[a-z_.]+').firstMatch(res.body)?.group(0);
      throw DropboxSyncException(
          'Dropbox 앱에 ${scope ?? '파일'} 권한이 없습니다. '
          'Dropbox 개발자 사이트의 Permissions 탭에서 체크하고 Submit한 뒤, '
          '여기서 연결 해제 후 다시 연결해 주세요.');
    }
    if (res.statusCode == 401) {
      _accessToken = null;
      throw const DropboxSyncException('Dropbox 인증이 만료되었습니다. 다시 시도해 주세요.');
    }
    if (res.statusCode == 409 && res.body.contains('not_found')) {
      throw const DropboxSyncException(
          'Dropbox에서 Scrivener 프로젝트 폴더를 찾지 못했습니다. 설정의 경로를 확인해 주세요.');
    }
    throw DropboxSyncException('Dropbox 오류 (${res.statusCode})');
  }

  static Map<String, dynamic> _decode(http.Response res) {
    try {
      final v = jsonDecode(utf8.decode(res.bodyBytes));
      return v is Map<String, dynamic> ? v : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }
}

class _DropboxFile {
  _DropboxFile(this.id, this.rev, this.modified);
  final String id;
  final String rev;
  final DateTime modified;
}

/// 내려받은 Scrivener 일기 파일 한 버전
class ScrivenerDiaryFile {
  const ScrivenerDiaryFile({
    required this.id,
    required this.rev,
    required this.modified,
    required this.rtf,
    required this.entries,
  });

  final String id;

  /// Dropbox 파일 버전. 올릴 때 이 버전일 때만 덮어씀
  final String rev;
  final DateTime modified;
  final String rtf;

  /// 날짜별 본문
  final Map<DateTime, String> entries;
}

class DropboxSyncException implements Exception {
  const DropboxSyncException(this.message, {this.invalidGrant = false});
  final String message;

  /// 인증 코드나 갱신 토큰이 더 이상 유효하지 않음
  final bool invalidGrant;

  @override
  String toString() => message;
}
