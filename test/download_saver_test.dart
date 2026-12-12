import 'dart:convert';
import 'dart:typed_data';

import 'package:emotune_diary/download_saver.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('emotune/downloads');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('파일 이름·형식·내용을 네이티브로 넘기고, 저장 위치를 돌려준다', () async {
    MethodCall? received;
    messenger.setMockMethodCallHandler(channel, (call) async {
      received = call;
      return 'Download/emotune_diary_1.txt';
    });

    final bytes = Uint8List.fromList(utf8.encode('한글 일기'));
    final path = await DownloadSaver.save(
      fileName: 'emotune_diary_1.txt',
      bytes: bytes,
      mimeType: 'text/plain',
    );

    expect(path, 'Download/emotune_diary_1.txt');
    expect(received!.method, 'saveToDownloads');
    expect(received!.arguments['fileName'], 'emotune_diary_1.txt');
    expect(received!.arguments['mimeType'], 'text/plain');
    expect(utf8.decode(received!.arguments['bytes'] as Uint8List), '한글 일기');
  });

  test('권한 거부는 안내 문구가 있는 예외로 바꾼다', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'permission_denied');
    });
    expect(
      () => DownloadSaver.save(
        fileName: 'a.db',
        bytes: Uint8List(0),
        mimeType: 'application/octet-stream',
      ),
      throwsA(isA<DownloadSaveException>().having(
        (e) => e.message,
        'message',
        contains('권한'),
      )),
    );
  });

  test('그 밖의 저장 실패도 DownloadSaveException으로 알린다', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'save_failed', message: 'disk full');
    });
    expect(
      () => DownloadSaver.save(
        fileName: 'a.txt',
        bytes: Uint8List(0),
        mimeType: 'text/plain',
      ),
      throwsA(isA<DownloadSaveException>()),
    );
  });
}
