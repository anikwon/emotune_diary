import 'dart:io';

import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'api_key_store.dart';
import 'emotune_server.dart';

/// 앱 안에 저장된 모든 데이터를 지웁니다. (설정 > 모든 데이터 삭제)
///
/// 지우는 것
/// - 일기 DB(diary.db)와 그 임시 파일
/// - 앱 전용 저장 공간의 내보내기·백업 사본 (emotune_diary_*)
/// - 임시 폴더(캐시) 전체
/// - Anthropic API 키 (보안 저장소)
/// - 설치 ID (보안 저장소)
///
/// 지우지 않는 것
/// - 다운로드 폴더에 저장된 백업 파일: 사용자가 직접 보관하는 파일이라 앱이 임의로 지우지 않습니다.
/// - 서버의 익명 집계 값: 설치 ID와 연결되지 않은 날짜별 합계입니다.
class DataEraser {
  DataEraser({ApiKeyStore? keyStore, EmotuneServer? server})
      : _keyStore = keyStore ?? ApiKeyStore(),
        _server = server ?? EmotuneServer();

  final ApiKeyStore _keyStore;
  final EmotuneServer _server;

  /// [db]는 호출하기 전에 닫아 두어야 합니다. 지운 뒤 빈 DB는 호출한 쪽에서 다시 엽니다.
  Future<void> eraseAll(Database db) async {
    await db.close();

    final dbPath = join(await getDatabasesPath(), 'diary.db');
    await deleteDatabase(dbPath); // diary.db, -journal, -wal 까지 함께 지움

    final docsDir = await getApplicationDocumentsDirectory();
    if (await docsDir.exists()) {
      await for (final entity in docsDir.list()) {
        if (entity is File &&
            basename(entity.path).startsWith('emotune_diary_')) {
          await entity.delete();
        }
      }
    }

    final tempDir = await getTemporaryDirectory();
    if (await tempDir.exists()) {
      await for (final entity in tempDir.list()) {
        await entity.delete(recursive: true);
      }
    }

    await _keyStore.delete();
    await _server.forgetInstallId();
  }
}
