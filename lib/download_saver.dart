import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// 파일을 Android 휴대폰의 기본 "다운로드(Download)" 폴더에 저장합니다.
///
/// 실제 저장은 Android 네이티브 코드(MainActivity.kt의 'emotune/downloads' 채널)가
/// 담당합니다. Android 10 이상은 MediaStore를 쓰므로 저장소 권한이 필요 없고,
/// Android 9 이하는 처음 저장할 때 저장소 권한을 묻습니다.
///
/// 다운로드 폴더는 파일 관리자 등 다른 앱에서도 볼 수 있는 공용 폴더입니다.
class DownloadSaver {
  DownloadSaver._();

  static const MethodChannel _channel = MethodChannel('emotune/downloads');

  /// 이 기기에서 다운로드 폴더 저장을 쓸 수 있는지 (Android만 지원)
  static bool get isSupported => Platform.isAndroid;

  /// [bytes]를 다운로드 폴더에 [fileName]으로 저장하고,
  /// 실제 저장 위치를 "Download/파일이름" 형태로 돌려줍니다.
  /// (같은 이름이 이미 있으면 "파일이름 (1)"처럼 바뀔 수 있습니다)
  ///
  /// 실패하면 화면에 보여줄 수 있는 메시지를 담은 [DownloadSaveException]을 던집니다.
  static Future<String> save({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    try {
      final path = await _channel.invokeMethod<String>('saveToDownloads', {
        'fileName': fileName,
        'mimeType': mimeType,
        'bytes': bytes,
      });
      return path ?? 'Download/$fileName';
    } on PlatformException catch (e) {
      throw DownloadSaveException(
        e.code == 'permission_denied'
            ? '저장소 권한이 없어 다운로드 폴더에 저장하지 못했습니다.'
            : '다운로드 폴더에 저장하지 못했습니다: ${e.message ?? e.code}',
      );
    } on MissingPluginException {
      throw const DownloadSaveException('이 기기에서는 다운로드 폴더 저장을 지원하지 않습니다.');
    }
  }
}

class DownloadSaveException implements Exception {
  const DownloadSaveException(this.message);

  final String message;

  @override
  String toString() => message;
}
