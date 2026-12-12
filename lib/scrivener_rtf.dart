/// Scrivener 일기 파일(content.rtf)을 날짜별 일기 본문으로 나누는 도구.
///
/// 일기 파일 형식 (PC에서 Scrivener로 작성):
///   3월 6일, 금요일
///   본문 줄...
///   (빈 줄)
///   3월 7일, 토요일
///   ...
/// 첫 날짜 줄 앞의 내용(머리말)은 무시합니다.
class ScrivenerRtf {
  ScrivenerRtf._();

  /// 날짜 줄: "3월 6일, 금요일" (쉼표·공백은 조금 달라도 인식)
  static final RegExp _header = RegExp(
    r'^\s*(\d{1,2})\s*월\s*(\d{1,2})\s*일\s*[,，]?\s*([월화수목금토일])요일\s*$',
  );

  /// RTF 문서를 날짜별 본문으로 나눕니다.
  ///
  /// 일기 파일에는 연도가 없으므로 [fileModified](파일을 마지막으로 고친 시각)의
  /// 연도를 씁니다. 단, 날짜의 월이 고친 달보다 뒤면(예: 1월에 고친 파일의 12월 일기)
  /// 전년도 일기로 봅니다.
  static Map<DateTime, String> parseDiary(String rtf, DateTime fileModified) {
    return splitByDate(toPlainText(rtf), fileModified);
  }

  /// 일반 텍스트를 날짜별 본문으로 나눕니다. 같은 날짜가 두 번 나오면 이어 붙입니다.
  static Map<DateTime, String> splitByDate(String text, DateTime fileModified) {
    final result = <DateTime, String>{};
    DateTime? current;
    final body = <String>[];

    void flush() {
      final date = current;
      if (date == null) return;
      final content = _trimBlankLines(body);
      if (content.isNotEmpty) {
        final prev = result[date];
        result[date] = prev == null ? content : '$prev\n\n$content';
      }
      body.clear();
    }

    for (final line in text.split('\n')) {
      final m = _header.firstMatch(line);
      if (m != null) {
        final month = int.parse(m.group(1)!);
        final day = int.parse(m.group(2)!);
        if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
          flush();
          final year =
              month > fileModified.month ? fileModified.year - 1 : fileModified.year;
          current = DateTime(year, month, day);
          continue;
        }
      }
      if (current != null) body.add(line.trimRight());
    }
    flush();
    return result;
  }

  static String _trimBlankLines(List<String> lines) {
    var start = 0;
    var end = lines.length;
    while (start < end && lines[start].trim().isEmpty) {
      start++;
    }
    while (end > start && lines[end - 1].trim().isEmpty) {
      end--;
    }
    return lines.sublist(start, end).join('\n');
  }

  /// 본문으로 출력하지 않는 RTF 그룹(글꼴표, 색상표, 문서 정보 등)
  static const Set<String> _skipDestinations = {
    'fonttbl', 'colortbl', 'stylesheet', 'info', 'pict', 'header', 'footer',
    'headerl', 'headerr', 'headerf', 'footerl', 'footerr', 'footerf',
    'listtable', 'listoverridetable', 'revtbl', 'rsidtbl', 'generator',
    'xmlnstbl', 'themedata', 'colorschememapping', 'latentstyles',
    'datastore', 'fldinst', 'object', 'nonshppict', 'filetbl',
  };

  /// cp1252에서 latin-1과 다른 0x80~0x9F 문자
  static const Map<int, int> _cp1252 = {
    0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026,
    0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160,
    0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019,
    0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
    0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153,
    0x9E: 0x017E, 0x9F: 0x0178,
  };

  static const Map<String, String> _symbolWords = {
    'par': '\n', 'line': '\n', 'sect': '\n', 'page': '\n', 'row': '\n',
    'tab': '\t', 'cell': '\t',
    'emdash': '—', 'endash': '–', 'bullet': '•',
    'lquote': '‘', 'rquote': '’',
    'ldblquote': '“', 'rdblquote': '”',
    'emspace': ' ', 'enspace': ' ', 'qmspace': ' ',
  };

  /// RTF를 일반 텍스트로 변환합니다 (서식은 버리고 글자와 줄바꿈만 남김).
  ///
  /// 한글은 \uN 으로 들어 있고, 뒤따르는 \'xx 대체 문자(\ucN 개)는 건너뜁니다.
  static String toPlainText(String rtf) {
    final out = StringBuffer();
    // 그룹별 상태: [건너뛰는 중?, \uc 값]
    final skipStack = <bool>[false];
    final ucStack = <int>[1];
    var groupStart = false; // 방금 '{'를 만났는지 (그룹의 첫 제어어 판별용)
    var pendingFallback = 0; // \uN 뒤에 건너뛸 대체 문자 수

    bool skipping() => skipStack.last;

    void emit(String s) {
      if (!skipping()) out.write(s);
    }

    var i = 0;
    final n = rtf.length;
    while (i < n) {
      final c = rtf[i];
      if (c == '{') {
        skipStack.add(skipStack.last);
        ucStack.add(ucStack.last);
        groupStart = true;
        pendingFallback = 0;
        i++;
        continue;
      }
      if (c == '}') {
        if (skipStack.length > 1) {
          skipStack.removeLast();
          ucStack.removeLast();
        }
        groupStart = false;
        pendingFallback = 0;
        i++;
        continue;
      }
      if (c == '\r' || c == '\n') {
        i++;
        continue;
      }
      if (c != '\\') {
        groupStart = false;
        if (pendingFallback > 0) {
          pendingFallback--;
        } else {
          emit(c);
        }
        i++;
        continue;
      }

      // 백슬래시: 제어어 또는 제어 기호
      if (i + 1 >= n) break;
      final next = rtf[i + 1];

      if (next == '\'') {
        // \'xx : 코드페이지 바이트
        final hex = i + 4 <= n ? rtf.substring(i + 2, i + 4) : '';
        final byte = int.tryParse(hex, radix: 16);
        i += 4;
        groupStart = false;
        if (pendingFallback > 0) {
          pendingFallback--;
        } else if (byte != null) {
          emit(String.fromCharCode(_cp1252[byte] ?? byte));
        }
        continue;
      }

      if (!_isLetter(next)) {
        // 제어 기호
        i += 2;
        groupStart = false;
        switch (next) {
          case '*':
            skipStack[skipStack.length - 1] = true;
            break;
          case '\\':
          case '{':
          case '}':
            if (pendingFallback > 0) {
              pendingFallback--;
            } else {
              emit(next);
            }
            break;
          case '~':
            emit(' ');
            break;
          case '_':
            emit('-');
            break;
          case '\n':
          case '\r':
            emit('\n');
            break;
          default:
            break; // \- (선택적 하이픈) 등은 무시
        }
        continue;
      }

      // 제어어: 영문자 + 선택적 숫자 매개변수 + 선택적 공백 구분자
      var j = i + 1;
      while (j < n && _isLetter(rtf[j])) {
        j++;
      }
      final word = rtf.substring(i + 1, j);
      int? param;
      final paramStart = j;
      if (j < n && (rtf[j] == '-' || _isDigit(rtf[j]))) {
        j++;
        while (j < n && _isDigit(rtf[j])) {
          j++;
        }
        param = int.tryParse(rtf.substring(paramStart, j));
      }
      if (j < n && rtf[j] == ' ') j++;
      i = j;

      final wasGroupStart = groupStart;
      groupStart = false;

      if (wasGroupStart && _skipDestinations.contains(word)) {
        skipStack[skipStack.length - 1] = true;
        continue;
      }

      if (word == 'u' && param != null) {
        final code = param < 0 ? param + 65536 : param;
        if (!skipping()) out.writeCharCode(code);
        pendingFallback = ucStack.last;
        continue;
      }
      if (word == 'uc' && param != null) {
        ucStack[ucStack.length - 1] = param;
        continue;
      }
      // 다른 제어어를 만나면 대체 문자 건너뛰기는 끝난 것으로 봄
      pendingFallback = 0;
      final symbol = _symbolWords[word];
      if (symbol != null) emit(symbol);
    }
    return out.toString();
  }

  static bool _isLetter(String ch) {
    final c = ch.codeUnitAt(0);
    return (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
  }

  static bool _isDigit(String ch) {
    final c = ch.codeUnitAt(0);
    return c >= 0x30 && c <= 0x39;
  }
}
