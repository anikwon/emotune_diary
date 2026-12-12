import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Anthropic API 키 보관소.
///
/// 키는 코드에 넣지 않고, 사용자가 설정 화면에서 입력한 값을
/// flutter_secure_storage(Android Keystore / iOS Keychain 기반 암호화 저장소)에 저장합니다.
/// 일기 DB(diary.db)와는 별도로 저장되므로 백업 파일에도 키는 포함되지 않습니다.
class ApiKeyStore {
  ApiKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              // Android: SharedPreferences 대신 EncryptedSharedPreferences 사용
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final FlutterSecureStorage _storage;

  static const String _key = 'anthropic_api_key';

  /// 저장된 키. 없으면 null
  Future<String?> read() async {
    final value = await _storage.read(key: _key);
    if (value == null || value.trim().isEmpty) return null;
    return value.trim();
  }

  /// 키 저장 (앞뒤 공백 제거)
  Future<void> save(String apiKey) =>
      _storage.write(key: _key, value: apiKey.trim());

  /// 키 삭제
  Future<void> delete() => _storage.delete(key: _key);

  /// 키가 저장되어 있는지
  Future<bool> hasKey() async => (await read()) != null;

  /// 화면 표시용으로 키 일부만 보여줌 (예: sk-ant-…abcd)
  static String mask(String apiKey) {
    if (apiKey.length <= 12) return '••••';
    return '${apiKey.substring(0, 7)}…${apiKey.substring(apiKey.length - 4)}';
  }
}
