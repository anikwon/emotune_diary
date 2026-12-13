import 'dart:convert';

import 'package:emotune_diary/dropbox_sync.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'dropbox_app_key': 'appkey',
      'dropbox_refresh_token': 'refresh',
      'dropbox_scrivener_path': '/Apps/Scrivener/Diary.scriv',
    });
  });

  test('가장 최근에 수정된 content.rtf를 내려받아 날짜별로 나눔', () async {
    final requests = <String>[];
    final client = MockClient((req) async {
      requests.add(req.url.path);
      switch (req.url.path) {
        case '/oauth2/token':
          expect(req.bodyFields['grant_type'], 'refresh_token');
          expect(req.bodyFields['client_id'], 'appkey');
          return _json({'access_token': 'tok', 'expires_in': 14400});
        case '/2/files/list_folder':
          expect(req.headers['Authorization'], 'Bearer tok');
          expect(jsonDecode(req.body)['path'],
              '/Apps/Scrivener/Diary.scriv/Files/Data');
          return _json({
            'entries': [
              {'.tag': 'folder', 'name': 'A'},
              {
                '.tag': 'file',
                'name': 'content.rtf',
                'id': 'id:old',
                'client_modified': '2026-05-14T00:00:00Z',
              },
            ],
            'has_more': true,
            'cursor': 'c1',
          });
        case '/2/files/list_folder/continue':
          return _json({
            'entries': [
              {
                '.tag': 'file',
                'name': 'content.rtf',
                'id': 'id:new',
                'client_modified': '2026-12-11T03:00:00Z',
              },
              {
                '.tag': 'file',
                'name': 'notes.rtf',
                'id': 'id:other',
                'client_modified': '2026-12-12T00:00:00Z',
              },
            ],
            'has_more': false,
          });
        case '/2/files/download':
          expect(jsonDecode(req.headers['Dropbox-API-Arg']!)['path'], 'id:new');
          // "12월 11일, 금요일" + 본문 (한글은 \uN? 형식)
          const rtf = '{\\rtf1 \\uc1 12\\u50900? 11\\u51068?, '
              '\\u44552?\\u50836?\\u51068?\\par hello\\par}';
          return http.Response(rtf, 200);
      }
      return http.Response('not found', 404);
    });

    final sync = DropboxSync(client: client);
    final entries = await sync.fetchDiaryEntries();
    expect(entries, {DateTime(2026, 12, 11): 'hello'});
    expect(requests.where((p) => p == '/oauth2/token'), hasLength(1));
  });

  test('프로젝트 폴더가 없으면 경로 확인 안내', () async {
    final client = MockClient((req) async {
      if (req.url.path == '/oauth2/token') {
        return _json({'access_token': 'tok', 'expires_in': 14400});
      }
      return _json({'error_summary': 'path/not_found/..'}, 409);
    });
    expect(
      DropboxSync(client: client).fetchDiaryEntries(),
      throwsA(isA<DropboxSyncException>()
          .having((e) => e.message, 'message', contains('경로'))),
    );
  });

  test('권한이 빠져 있으면 어떤 권한인지 알려 줌', () async {
    final client = MockClient((req) async {
      if (req.url.path == '/oauth2/token') {
        return _json({'access_token': 'tok', 'expires_in': 14400});
      }
      return http.Response(
          'Error in call to API function "files/list_folder": Your app is not '
          "permitted to access this endpoint because it does not have the "
          "required scope 'files.metadata.read'.",
          400);
    });
    expect(
      DropboxSync(client: client).fetchDiaryEntries(),
      throwsA(isA<DropboxSyncException>().having(
          (e) => e.message, 'message', contains('files.metadata.read 권한이 없습니다'))),
    );
  });

  test('연결이 취소된 갱신 토큰이면 다시 연결 안내', () async {
    final client = MockClient(
        (req) async => _json({'error': 'invalid_grant'}, 400));
    expect(
      DropboxSync(client: client).fetchDiaryEntries(),
      throwsA(isA<DropboxSyncException>()
          .having((e) => e.message, 'message', contains('다시 연결'))),
    );
  });

  test('로그인: 승인 주소 생성 후 코드 교환으로 연결됨', () async {
    FlutterSecureStorage.setMockInitialValues({});
    String? verifier;
    final client = MockClient((req) async {
      expect(req.bodyFields['grant_type'], 'authorization_code');
      expect(req.bodyFields['code'], 'CODE');
      verifier = req.bodyFields['code_verifier'];
      return _json({
        'access_token': 'tok',
        'expires_in': 14400,
        'refresh_token': 'r',
      });
    });
    final sync = DropboxSync(client: client);
    expect(await sync.isConnected(), isFalse);

    final uri = await sync.beginAuth(' myKey ');
    expect(uri.queryParameters['client_id'], 'myKey');
    expect(uri.queryParameters['token_access_type'], 'offline');
    expect(uri.queryParameters['code_challenge_method'], 'S256');
    expect(uri.queryParameters['scope'],
        'files.metadata.read files.content.read files.content.write');

    await sync.completeAuth(' CODE ');
    expect(verifier, isNotNull);
    expect(await sync.isConnected(), isTrue);

    await sync.disconnect();
    expect(await sync.isConnected(), isFalse);
    expect(await sync.readAppKey(), 'myKey');
  });

  test('프로젝트 경로 정리', () async {
    final sync = DropboxSync(client: MockClient((_) async => http.Response('', 500)));
    await sync.saveProjectPath(' Apps/Scrivener/Other.scriv/ ');
    expect(await sync.readProjectPath(), '/Apps/Scrivener/Other.scriv');
    await sync.saveProjectPath('');
    expect(await sync.readProjectPath(), '');
  });

  test('프로젝트 경로가 없으면 입력 안내', () async {
    FlutterSecureStorage.setMockInitialValues({
      'dropbox_app_key': 'appkey',
      'dropbox_refresh_token': 'refresh',
    });
    final client = MockClient(
        (req) async => _json({'access_token': 'tok', 'expires_in': 14400}));
    expect(
      DropboxSync(client: client).fetchDiaryEntries(),
      throwsA(isA<DropboxSyncException>()
          .having((e) => e.message, 'message', contains('경로를 입력'))),
    );
  });

  group('PC 일기로 보내기', () {
    const rtf = '{\\rtf1 \\uc1 12\\u50900? 11\\u51068?, '
        '\\u44552?\\u50836?\\u51068?\\par hello\\par}';

    MockClient client(Future<http.Response> Function(http.Request) upload) =>
        MockClient((req) async {
          switch (req.url.path) {
            case '/oauth2/token':
              return _json({'access_token': 'tok', 'expires_in': 14400});
            case '/2/files/list_folder':
              return _json({
                'entries': [
                  {
                    '.tag': 'file',
                    'name': 'content.rtf',
                    'id': 'id:new',
                    'rev': 'rev1',
                    'client_modified': '2026-12-11T03:00:00Z',
                  },
                ],
                'has_more': false,
              });
            case '/2/files/download':
              return http.Response(rtf, 200);
            case '/2/files/upload':
              return upload(req);
          }
          return http.Response('not found', 404);
        });

    test('내려받은 버전 위에만 덮어쓰고 넣은 일기를 돌려줌', () async {
      http.Request? uploaded;
      final sync = DropboxSync(client: client((req) async {
        uploaded = req;
        return _json({'client_modified': '2026-12-13T00:00:00Z'});
      }));
      final file = await sync.fetchDiaryFile();
      expect(file.rev, 'rev1');
      expect(file.entries, {DateTime(2026, 12, 11): 'hello'});

      final after =
          await sync.appendEntries(file, {DateTime(2026, 12, 12): '폰에서'});
      final arg = jsonDecode(uploaded!.headers['Dropbox-API-Arg']!);
      expect(arg['path'], 'id:new');
      expect(arg['mode'], {'.tag': 'update', 'update': 'rev1'});
      expect(arg['autorename'], false);
      // 원래 바이트가 앞부분에 그대로 있음
      expect(latin1.decode(uploaded!.bodyBytes),
          startsWith(rtf.substring(0, rtf.length - 1)));
      expect(after, {
        DateTime(2026, 12, 11): 'hello',
        DateTime(2026, 12, 12): '폰에서',
      });
    });

    test('그사이 PC에서 파일이 바뀌었으면 거부됨을 알림', () async {
      final sync = DropboxSync(
          client: client((req) async => _json(
              {'error_summary': 'path/conflict/file/..'}, 409)));
      final file = await sync.fetchDiaryFile();
      expect(
        sync.appendEntries(file, {DateTime(2026, 12, 12): 'x'}),
        throwsA(isA<DropboxSyncException>()
            .having((e) => e.message, 'message', contains('PC에서 일기 파일이 바뀌어'))),
      );
    });

    test('쓰기 권한이 없으면 어떤 권한인지 알려 줌', () async {
      final sync = DropboxSync(
          client: client((req) async => _json({
                'error_summary': 'missing_scope/..',
                'error': {
                  '.tag': 'missing_scope',
                  'required_scope': 'files.content.write',
                },
              }, 401)));
      final file = await sync.fetchDiaryFile();
      expect(
        sync.appendEntries(file, {DateTime(2026, 12, 12): 'x'}),
        throwsA(isA<DropboxSyncException>().having((e) => e.message, 'message',
            contains('files.content.write 권한이 없습니다'))),
      );
    });
  });

  test('다른 화면에서 다시 연결하면 이전 연결의 액세스 토큰을 버림', () async {
    final usedTokens = <String>[];
    final client = MockClient((req) async {
      switch (req.url.path) {
        case '/oauth2/token':
          // 갱신 토큰마다 다른 액세스 토큰
          return _json({
            'access_token': 'tok-${req.bodyFields['refresh_token']}',
            'expires_in': 14400,
          });
        case '/2/files/list_folder':
          usedTokens.add(req.headers['Authorization']!);
          return _json({'entries': [], 'has_more': false});
      }
      return http.Response('not found', 404);
    });
    final main = DropboxSync(client: client);
    await expectLater(main.fetchDiaryEntries(), throwsA(isA<DropboxSyncException>()));

    // 설정 화면(별도 인스턴스)에서 다시 연결해 갱신 토큰이 바뀜
    await const FlutterSecureStorage()
        .write(key: 'dropbox_refresh_token', value: 'refresh2');
    await expectLater(main.fetchDiaryEntries(), throwsA(isA<DropboxSyncException>()));

    expect(usedTokens, ['Bearer tok-refresh', 'Bearer tok-refresh2']);
  });
}
