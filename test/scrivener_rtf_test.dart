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

  group('일기 끼워 넣기', () {
    final modified = DateTime(2026, 12, 13);

    test('날짜 순서에 맞는 자리와 문서 끝에 넣고 기존 RTF는 그대로 둠', () {
      final rtf = _doc([
        '* 머리말',
        '',
        '3월 6일, 금요일',
        '첫 날',
        '',
        '3월 9일, 월요일',
        '셋째 날',
      ]);
      final out = ScrivenerRtf.insertEntries(rtf, {
        DateTime(2026, 3, 12): '마지막 {중괄호} \\ 끝',
        DateTime(2026, 3, 7): '둘째 날\n\n두 문단',
        DateTime(2026, 3, 1): '머리말 다음',
        DateTime(2026, 3, 8): '여덟',
      }, modified);

      final entries = ScrivenerRtf.parseDiary(out, modified);
      expect(entries.keys, [
        DateTime(2026, 3, 1),
        DateTime(2026, 3, 6),
        DateTime(2026, 3, 7),
        DateTime(2026, 3, 8),
        DateTime(2026, 3, 9),
        DateTime(2026, 3, 12),
      ]);
      expect(entries[DateTime(2026, 3, 6)], '첫 날');
      expect(entries[DateTime(2026, 3, 7)], '둘째 날\n\n두 문단');
      expect(entries[DateTime(2026, 3, 9)], '셋째 날');
      expect(entries[DateTime(2026, 3, 12)], '마지막 {중괄호} \\ 끝');

      // 기존 글자는 한 글자도 지워지지 않음 (끼워 넣은 부분만 늘어남)
      var k = 0;
      for (final ch in rtf.split('')) {
        k = out.indexOf(ch, k);
        expect(k, isNot(-1));
        k++;
      }

      // 빈 줄로 일기 사이가 구분됨
      final text = ScrivenerRtf.toPlainText(out);
      expect(text, contains('3월 1일, 일요일\n머리말 다음\n\n3월 6일, 금요일'));
      expect(text, contains('셋째 날\n\n3월 12일, 목요일\n마지막'));
      expect(out.endsWith('}'), isTrue);
    });

    test('이모지와 탭도 그대로 돌아옴', () {
      final rtf = _doc(['3월 6일, 금요일', '첫 날']);
      final out = ScrivenerRtf.insertEntries(
          rtf, {DateTime(2026, 3, 10): '좋은 날 😀\t끝'}, modified);
      expect(ScrivenerRtf.parseDiary(out, modified)[DateTime(2026, 3, 10)],
          '좋은 날 😀\t끝');
    });

    test('끝에 빈 줄이 이미 있으면 빈 줄을 더 넣지 않음', () {
      final rtf = _doc(['3월 6일, 금요일', '첫 날', '', '']);
      final out = ScrivenerRtf.insertEntries(
          rtf, {DateTime(2026, 3, 7): '다음'}, modified);
      expect(ScrivenerRtf.toPlainText(out),
          endsWith('첫 날\n\n3월 7일, 토요일\n다음'));
    });

    test('보낼 일기 고르기', () {
      final now = DateTime(2026, 12, 13, 10);
      final picked = ScrivenerRtf.pickEntriesToSend({
        DateTime.utc(2026, 12, 1): ' 보냄 ',
        DateTime.utc(2026, 12, 2): 'PC에 있음',
        DateTime.utc(2026, 12, 3): '  ',
        DateTime.utc(2026, 12, 14): '내일',
        DateTime.utc(2025, 12, 31): '작년',
        DateTime.utc(2026, 1, 5): '올해 1월',
      }, {
        DateTime(2026, 12, 2),
      }, now);
      expect(picked, {
        DateTime(2026, 12, 1): '보냄',
        DateTime(2026, 1, 5): '올해 1월',
      });

      // 1월에 보내면 12월 일기는 전년도로 봄
      final jan = ScrivenerRtf.pickEntriesToSend({
        DateTime.utc(2026, 12, 31): '연말',
        DateTime.utc(2026, 1, 3): '작년 1월',
      }, {}, DateTime(2027, 1, 2));
      expect(jan.keys, [DateTime(2026, 12, 31)]);
    });
  });
}
