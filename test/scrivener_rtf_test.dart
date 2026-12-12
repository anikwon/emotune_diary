import 'package:emotune_diary/scrivener_rtf.dart';
import 'package:flutter_test/flutter_test.dart';

/// 한 글자를 Scrivener 방식(\uN + 대체 바이트 2개)으로 인코딩
String _u(String text) => text.runes.map((r) {
      if (r < 0x80) return String.fromCharCode(r);
      return "\\u$r\\'3F\\'3F";
    }).join();

String _doc(List<String> lines) => [
      r'{\rtf1\ansi\ansicpg1252\uc1\deff0',
      r"{\fonttbl{\f0\fmodern\fcharset129 KoPub\'B5\'B8;}}",
      r'{\colortbl;\red0\green0\blue0;}',
      r'{\*\expandedcolortbl;;}',
      r'\paperw12240\f0\fs24',
      for (final l in lines)
        '\\par\\plain {\\f1\\fs24 \\loch\\af1\\uc2 ${_u(l)}}',
      '}',
    ].join('\n');

void main() {
  test('RTF를 한글 일반 텍스트로 변환 (글꼴표 등은 제외)', () {
    final text = ScrivenerRtf.toPlainText(_doc(['안녕, 일기 (1)']));
    expect(text.trim(), '안녕, 일기 (1)');
    expect(text, isNot(contains('KoPub')));
  });

  test('cp1252 기호와 이스케이프 문자', () {
    final text = ScrivenerRtf.toPlainText(
        r"{\rtf1 a\'93b\'94 \{x\} \\ c\emdash d}");
    expect(text, 'a“b” {x} \\ c—d');
  });

  test('날짜 줄로 일기를 나누고 머리말은 버림', () {
    final rtf = _doc([
      '* 머리말',
      '',
      '3월 6일, 금요일',
      '첫 줄',
      '둘째 줄',
      '',
      '',
      '3월 7일, 토요일',
      '다음 날',
    ]);
    final entries =
        ScrivenerRtf.parseDiary(rtf, DateTime(2026, 12, 9));
    expect(entries.keys, [DateTime(2026, 3, 6), DateTime(2026, 3, 7)]);
    expect(entries[DateTime(2026, 3, 6)], '첫 줄\n둘째 줄');
    expect(entries[DateTime(2026, 3, 7)], '다음 날');
  });

  test('1월에 고친 파일의 12월 일기는 전년도로 봄', () {
    final entries = ScrivenerRtf.splitByDate(
        '12월 31일, 목요일\n연말\n1월 1일, 금요일\n새해', DateTime(2027, 1, 2));
    expect(entries.keys, [DateTime(2026, 12, 31), DateTime(2027, 1, 1)]);
  });

  test('본문 속 날짜 문장은 날짜 줄로 보지 않음', () {
    final entries = ScrivenerRtf.splitByDate(
        '3월 6일, 금요일\n3월 7일, 토요일에 만나기로 했다.', DateTime(2026, 5, 1));
    expect(entries, {DateTime(2026, 3, 6): '3월 7일, 토요일에 만나기로 했다.'});
  });

  test('본문이 없는 날짜는 결과에 넣지 않음', () {
    final entries = ScrivenerRtf.splitByDate(
        '3월 6일, 금요일\n\n3월 7일, 토요일\n내용', DateTime(2026, 5, 1));
    expect(entries.keys, [DateTime(2026, 3, 7)]);
  });
}
