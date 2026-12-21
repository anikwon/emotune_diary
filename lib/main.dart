import 'dart:io';
import 'dart:convert';
import 'package:path_provider/path_provider.dart';
import 'package:emotune_diary/graph_dialog.dart';
import 'package:emotune_diary/donation/donation_page.dart';
import 'package:emotune_diary/donation/donation_store.dart';
import 'package:emotune_diary/emotune_server.dart';
import 'package:emotune_diary/feedback_dialog.dart';
import 'package:emotune_diary/splash_screen.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:emotune_diary/mood_analyzer.dart';
import 'package:emotune_diary/ai_mood_service.dart';
import 'package:emotune_diary/api_key_store.dart';
import 'package:emotune_diary/energy_scale.dart';
import 'package:emotune_diary/privacy_notice.dart';
import 'package:emotune_diary/settings_page.dart';
import 'package:emotune_diary/energy_icon.dart';
import 'package:emotune_diary/diary_dialogs.dart';
import 'package:emotune_diary/home_layout.dart';
import 'package:emotune_diary/download_saver.dart';
import 'package:emotune_diary/data_eraser.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.edgeToEdge,
    overlays: [SystemUiOverlay.top],
  );
  runApp(MyApp());
  // 후원 결제 결과 듣기 시작 + 확정 안 된 예전 구매 마저 확정 (실패해도 앱은 그대로)
  DonationStore.instance.start(donationTiers.map((t) => t.productId).toSet());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EmoTune',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.light(
          primary: Colors.grey.shade800,
          secondary: Colors.grey.shade800,
        ),
        radioTheme: RadioThemeData(
          fillColor: WidgetStateProperty.all(Colors.grey.shade800),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: Colors.grey.shade800,
          ),
        ),
      ),
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: [
        const Locale('ko', 'KR'),
      ],
      home: SplashScreen(),
    );
  }
}

class EmotionDiary extends StatefulWidget {
  const EmotionDiary({super.key});

  @override
  _EmotionDiaryState createState() => _EmotionDiaryState();
}

class _EmotionDiaryState extends State<EmotionDiary> {
  late Database _database;
  DateTime _focusedDay = DateTime.now();
  DateTime _selectedDay = DateTime.now();
  final Map<DateTime, List<Map<String, dynamic>>> _diaryEntries = {};
  final TextEditingController _contentController = TextEditingController();
  String _selectedEmotion = '보통';
  CalendarFormat _calendarFormat = CalendarFormat.month;
  late ScrollController _scrollController;
  final double diaryCardHeight = 200.0;
  // AI 기록 카드에 추가되는 점수 줄 높이. 카드 전체 높이가 같도록 본문 영역에서 이만큼 뺌
  // (_scrollToSelectedDay가 카드 높이를 고정값으로 계산하기 때문)
  static const double _aiBadgeHeight = 16.0;
  final AudioPlayer _audioPlayer = AudioPlayer();
  MoodAlert? _moodAlert;

  // AI 자동 분석 (일기 본문 → 에너지/기분 1~10)
  final AiMoodService _aiService = AiMoodService();
  final ApiKeyStore _keyStore = ApiKeyStore();

  /// AI 분석을 쓸 수 있는지: EmoTune 서버가 설정된 빌드이거나, 본인 키를 넣은 경우
  Future<bool> _aiAvailable() async =>
      EmotuneServer.isConfigured || await _keyStore.hasKey();

  @override
  void initState() {
    super.initState();
    _initializeDatabase();
    _scrollController = ScrollController();
  }

  Future<void> _clearSharePlusCache() async {
    final cacheDir = await getTemporaryDirectory();
    final sharePlusCache = Directory('${cacheDir.path}/share_plus');
    if (await sharePlusCache.exists()) {
      await sharePlusCache.delete(recursive: true);
    }
  }

  Future<void> _initializeDatabase() async {
    try {
      final dbPath = join(await getDatabasesPath(), 'diary.db');
      _database = await openDatabase(
        dbPath,
        // 테이블 구조
        // - emotion: 5단계 에너지 이름 (직접 기록·AI 기록 모두 채움. 달력 아이콘과 변동 경고에 사용)
        // - energy, mood: AI가 준 1~10 정수 (직접 기록이면 NULL)
        // - source: 'manual'(직접 기록) 또는 'ai'(AI 자동 기록)
        onCreate: (db, version) async {
          await db.execute(
            "CREATE TABLE diaries(id INTEGER PRIMARY KEY, date TEXT, content TEXT, emotion TEXT, "
            "energy INTEGER, mood INTEGER, source TEXT NOT NULL DEFAULT '${EntrySource.manual}')",
          );
        },
        // v2: 기분(좋음/나쁨) → 에너지 수준(높음/낮음) 이름 변경.
        // 예전 백업을 복원해도 다시 열 때 이 변환이 실행됩니다.
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            for (final entry in MoodAnalyzer.legacyLabels.entries) {
              await db.update(
                'diaries',
                {'emotion': entry.value},
                where: 'emotion = ?',
                whereArgs: [entry.key],
              );
            }
          }
          // v3: AI 자동 기록용 컬럼 추가. 기존 기록은 모두 직접 기록(manual)으로 간주
          if (oldVersion < 3) {
            await db.execute('ALTER TABLE diaries ADD COLUMN energy INTEGER');
            await db.execute('ALTER TABLE diaries ADD COLUMN mood INTEGER');
            await db.execute(
              "ALTER TABLE diaries ADD COLUMN source TEXT NOT NULL DEFAULT '${EntrySource.manual}'",
            );
          }
          // v5: PC 일기(Dropbox) 연동 제거. v4에서 만든 보조 테이블을 지움
          if (oldVersion < 5) {
            await db.execute('DROP TABLE IF EXISTS pc_import_skip');
          }
        },
        version: 5,
      );
      await _loadDiaryEntries();
    } catch (e) {
      debugPrint('Database initialization error: $e');
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text('데이터베이스 초기화 중 오류가 발생했습니다'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _loadDiaryEntries() async {
    final maps = await _database.query('diaries');
    setState(() {
      _diaryEntries.clear();
      for (var map in maps) {
        DateTime date = DateTime.parse(map['date'].toString());
        if (_diaryEntries[date] == null) {
          _diaryEntries[date] = [];
        }
        _diaryEntries[date]!.add(map);
      }
    });

    // Scroll to last entry after loading
    if (_diaryEntries.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    }

    _checkMoodChanges();
  }

  Future<void> _playClickSound() async {
    await _audioPlayer.play(AssetSource('sounds/click.mp3'));
  }

  /// 직접 기록 저장: 에너지는 사용자가 고른 5단계, 기분은 AI가 본문을 읽고 매긴 1~10 값.
  ///
  /// - API 키가 있으면 저장 전에 본문을 AI로 보내 기분 점수를 받아옵니다
  ///   (사용자가 고른 에너지는 그대로 두고, AI 결과 중 기분만 사용).
  /// - 키가 없거나 분석에 실패해도 일기는 저장합니다(기분만 비어 있음).
  ///   직접 기록은 간단해야 하므로 AI 실패 때문에 저장이 막히지 않게 합니다.
  ///
  /// [DiaryWritePage.onSave] 형식에 맞춰, 실패 시 오류 문구를 / 성공 시 null을 돌려줍니다.
  Future<String?> _addOrUpdateDiary() async {
    int? mood;
    String? moodWarning;
    if (await _aiAvailable() && _contentController.text.trim().isNotEmpty) {
      try {
        mood = (await _aiService.analyze(_contentController.text)).mood;
      } on AiAnalysisException catch (e) {
        moodWarning = '기분 분석은 실패해 에너지만 저장했습니다: ${e.message}';
      }
    }

    await _database.insert(
      'diaries',
      {
        'date': _selectedDay.toString(),
        'content': _contentController.text,
        'emotion': _selectedEmotion,
        'mood': mood,
        'source': EntrySource.manual,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _playClickSound(); // 클릭 사운드 재생
    _loadDiaryEntries();

    // 저장은 성공했으므로 작성 화면은 닫히고, 기분 분석 실패만 알림으로 안내
    if (moodWarning != null && mounted) {
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text(moodWarning),
          backgroundColor: Colors.orange.shade700,
        ),
      );
    }
    return null;
  }

  /// 기존 일기를 AI로 분석해 기분 점수를 채우거나 다시 매깁니다.
  ///
  /// - '빈 것만': 기분 값이 없는 일기만 분석
  /// - '전체 다시': 이미 점수가 있는 일기도 다시 분석 (AI 지시문을 고친 뒤 기존 점수를 새 기준으로 맞출 때)
  ///   AI 자동 기록이면 에너지 점수도 새 결과로 바꾸고, 직접 기록은 에너지를 건드리지 않습니다.
  ///
  /// 여러 편의 본문이 한꺼번에 외부로 전송되므로, 몇 개를 보낼지 알려주고
  /// 사용자가 확인한 경우에만 실행합니다. 하나라도 실패하면 거기서 멈춥니다
  /// (이미 처리한 값은 유지되므로 '빈 것만'을 다시 실행하면 남은 것만 이어서 분석).
  Future<void> _backfillMood() async {
    if (!await _aiAvailable()) {
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text('메뉴 > 설정에서 Anthropic API 키를 먼저 입력해 주세요.'),
          backgroundColor: Colors.grey.shade600,
        ),
      );
      return;
    }

    // 본문이 있는 일기 전체와, 그중 기분 값이 없는 일기
    final allRows = await _database.query(
      'diaries',
      columns: ['id', 'content', 'mood', 'source'],
      where: "TRIM(content) != ''",
      orderBy: 'date ASC',
    );
    final missingRows = allRows.where((r) => r['mood'] == null).toList();
    if (!mounted) return;
    if (allRows.isEmpty) {
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text('분석할 일기(본문이 있는 일기)가 없습니다.'),
          backgroundColor: Colors.grey.shade600,
        ),
      );
      return;
    }

    // 어떤 일기를 보낼지 선택 (null = 취소)
    final rows = await showDialog<List<Map<String, Object?>>>(
      context: this.context,
      builder: (context) => AlertDialog(
        title: Text('기존 일기 기분 분석'),
        content: Text(
          '선택한 일기들의 본문을 Anthropic API로 보내 기분 점수(1~10)를 받아옵니다.\n\n'
          '• 빈 것만: 기분 값이 없는 일기 ${missingRows.length}개\n'
          '• 전체 다시: 본문이 있는 일기 ${allRows.length}개 (기존 점수를 새 기준으로 다시 매김)\n\n'
          '직접 고른 에너지는 바뀌지 않으며, 받아온 점수만 기기에 저장됩니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('취소'),
          ),
          if (missingRows.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(context, missingRows),
              child: Text('빈 것만'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, allRows),
            child: Text('전체 다시'),
          ),
        ],
      ),
    );
    if (rows == null || !mounted) return;

    // 진행 상황 표시 (닫기 불가 다이얼로그)
    final progress = ValueNotifier<int>(0);
    showDialog(
      context: this.context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: ValueListenableBuilder<int>(
            valueListenable: progress,
            builder: (context, done, _) => Row(
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 20),
                Text('분석 중... $done / ${rows.length}'),
              ],
            ),
          ),
        ),
      ),
    );

    String? error;
    for (final row in rows) {
      try {
        final result = await _aiService.analyze(row['content'] as String);
        final isAiEntry = row['source'] == EntrySource.ai;
        await _database.update(
          'diaries',
          {
            'mood': result.mood,
            // AI 자동 기록은 에너지도 AI가 매긴 값이므로 새 결과로 함께 갱신
            if (isAiEntry) ...{
              'energy': result.energy,
              'emotion': EnergyScale.energyLevelFromScore(result.energy),
            },
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
        progress.value++;
      } on AiAnalysisException catch (e) {
        error = e.message;
        break;
      }
    }

    if (!mounted) return;
    Navigator.of(this.context, rootNavigator: true).pop(); // 진행 다이얼로그 닫기
    final done = progress.value;
    progress.dispose();
    await _loadDiaryEntries();
    if (!mounted) return;

    ScaffoldMessenger.of(this.context).showSnackBar(
      SnackBar(
        content: Text(error == null
            ? '일기 $done개의 기분 분석을 마쳤습니다.'
            : '$done개 분석 후 중단했습니다: $error'),
        backgroundColor:
            error == null ? Colors.grey.shade600 : Colors.orange.shade700,
      ),
    );
  }

  /// AI 자동 기록 저장: 일기 본문을 AI로 분석해 에너지/기분(1~10)을 함께 저장
  ///
  /// 이때만 일기 본문이 외부(Anthropic API)로 전송됩니다.
  /// 분석에 실패하면 아무것도 저장하지 않고 오류 문구를 돌려줍니다
  /// (작성 화면이 닫히지 않으므로 쓴 글은 사라지지 않음).
  Future<String?> _addDiaryWithAi() async {
    final AiMoodResult result;
    try {
      result = await _aiService.analyze(_contentController.text);
    } on AiAnalysisException catch (e) {
      return e.message;
    }

    await _database.insert(
      'diaries',
      {
        'date': _selectedDay.toString(),
        'content': _contentController.text,
        // 달력 아이콘·변동 경고는 5단계 기준이므로 AI 에너지 점수를 5단계로 변환해 함께 저장
        'emotion': EnergyScale.energyLevelFromScore(result.energy),
        'energy': result.energy,
        'mood': result.mood,
        'source': EntrySource.ai,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _playClickSound();
    _loadDiaryEntries();
    return null;
  }

  /// 일기 수정 저장. API 키가 있으면 수정한 본문을 AI로 다시 분석해 점수를 갱신합니다.
  ///
  /// - AI 기록(에너지를 그대로 둔 경우): 에너지·기분 점수와 5단계 에너지를 모두 새 결과로 바꿈
  /// - 직접 기록, 또는 [switchToManual]이 true(AI 기록의 에너지를 사용자가 직접 바꾼 경우):
  ///   사용자가 고른 에너지는 그대로 두고 기분 점수만 새 결과로 바꿈
  /// - 키가 없거나 분석에 실패해도 본문은 저장하고, 기존 점수는 그대로 둠
  Future<void> _updateDiaryContent(int id, String emotion,
      {required bool isAi, bool switchToManual = false}) async {
    AiMoodResult? result;
    String? warning;
    if (await _aiAvailable() &&
        _contentController.text.trim().isNotEmpty &&
        mounted) {
      // 분석하는 동안 진행 표시 (닫기 불가 다이얼로그)
      showDialog(
        context: this.context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 20),
                Expanded(child: Text('AI가 수정한 일기를 분석 중...')),
              ],
            ),
          ),
        ),
      );
      try {
        result = await _aiService.analyze(_contentController.text);
      } on AiAnalysisException catch (e) {
        warning = '본문은 저장했지만 AI 재분석은 실패해 이전 점수를 유지합니다: ${e.message}';
      } finally {
        if (mounted) {
          Navigator.of(this.context, rootNavigator: true).pop(); // 진행 다이얼로그 닫기
        }
      }
    }
    final keepAiEnergy = isAi && !switchToManual;

    await _database.update(
      'diaries',
      {
        'content': _contentController.text,
        'emotion': (keepAiEnergy && result != null)
            ? EnergyScale.energyLevelFromScore(result.energy)
            : emotion,
        if (switchToManual) ...{
          'energy': null,
          'source': EntrySource.manual,
        },
        if (result != null) ...{
          'mood': result.mood,
          if (keepAiEnergy) 'energy': result.energy,
        },
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    await _playClickSound(); // 클릭 사운드 재생
    _loadDiaryEntries();

    if (warning != null && mounted) {
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text(warning),
          backgroundColor: Colors.orange.shade700,
        ),
      );
    }
  }

  Future<void> _deleteDiary(int id) async {
    await _database.delete(
      'diaries',
      where: 'id = ?',
      whereArgs: [id],
    );
    await _playClickSound(); // 클릭 사운드 재생
    _loadDiaryEntries();
  }

  List<Map<String, dynamic>> _getDiariesForDay(DateTime day) {
    // Normalize input date to remove time component
    final normalizedDay = DateTime(day.year, day.month, day.day);

    // Get entries and normalize stored dates
    final entries = _diaryEntries.entries.where((entry) {
      final entryDate =
          DateTime(entry.key.year, entry.key.month, entry.key.day);
      return entryDate.isAtSameMomentAs(normalizedDay);
    });

    return entries.isEmpty ? [] : entries.first.value;
  }

  List<DateTime> get _sortedDates {
    return _diaryEntries.keys.toList()..sort();
  }

  @override
  void dispose() {
    _clearSharePlusCache();
    _scrollController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  /// 카드에 AI 점수 줄을 표시하는지 (카드 높이 계산에도 사용)
  bool _hasScoreLine(Map<String, dynamic> diary) => diary['mood'] != null;

  // 일기 카드 오른쪽 위 표시.
  // 공통: 배터리 아이콘 + 5단계 에너지 이름
  // 기분 점수가 있으면 아래 줄에 AI 점수 표시
  //   - AI 자동 기록: 'AI · 에너지 7 · 기분 6'
  //   - 직접 기록:    'AI · 기분 6' (에너지는 사용자가 고른 값)
  Widget _buildEntryBadge(Map<String, dynamic> diary) {
    final emotion = diary['emotion'] as String;
    final isAi = diary['source'] == EntrySource.ai;
    final hasScoreLine = _hasScoreLine(diary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            EnergyIcon(emotion),
            SizedBox(width: 8),
            Text(emotion),
          ],
        ),
        if (hasScoreLine)
          SizedBox(
            height: _aiBadgeHeight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_awesome, size: 12, color: Colors.blueGrey),
                SizedBox(width: 4),
                Text(
                  isAi
                      ? 'AI · 에너지 ${diary['energy']} · 기분 ${diary['mood']}'
                      : 'AI · 기분 ${diary['mood']}',
                  style: TextStyle(fontSize: 11, color: Colors.blueGrey),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.grey.shade500,
        foregroundColor: Colors.white,
        centerTitle: true,
        // 앱 이름을 누르면 달력과 일기 카드가 오늘로 이동
        title: GestureDetector(
          onTap: _jumpToToday,
          child: Text(
            'EmoTune Diary',
            style: TextStyle(
              fontSize: 24,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
        leading: PopupMenuButton<String>(
          icon: Icon(Icons.menu),
          onSelected: (value) async {
            switch (value) {
              case '그래프':
                // 기간(주/월) 필터링과 날짜별 평균은 그래프 쪽(DailyAggregator)에서 처리
                final diaries =
                    await _database.query('diaries', orderBy: 'date ASC');

                if (context.mounted) {
                  showDialog(
                    context: context,
                    builder: (context) =>
                        MoodGraphDialog(diaryEntries: diaries),
                  );
                }
                break;
              case '일기 내보내기':
                _exportDiaries();
                break;
              case '백업/복원':
                showDialog(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(
                      '어떤 작업을 하시겠습니까?',
                      style: TextStyle(fontSize: 18),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _backupDatabase();
                        },
                        child: Text('백업'),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _restoreDatabase();
                        },
                        child: Text('복원'),
                      ),
                    ],
                  ),
                );
                break;
              case '유용한 링크':
                _showLinksDialog(context);
                break;
              case '기분 분석':
                _backfillMood();
                break;
              case '설정':
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => SettingsPage()),
                );
                break;
              case '후원':
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const DonationPage()),
                );
                break;
              case '의견':
                final sent = await showDialog<bool>(
                  context: context,
                  builder: (context) => const FeedbackDialog(),
                );
                if (sent == true && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('의견을 보냈습니다. 고맙습니다!'),
                    backgroundColor: Colors.grey.shade600,
                  ));
                }
                break;
              case '전체삭제':
                _confirmEraseAllData();
                break;
              case '정보':
                showDialog(
                  context: context,
                  builder: (context) => AboutDialog(
                    applicationName: 'EmoTune Diary',
                    applicationVersion: '1.0.8',
                    applicationIcon: Image.asset(
                      'assets/icon/app_icon.png',
                      width: 50,
                      height: 50,
                    ),
                    children: [
                      SizedBox(height: 5),
                      Text(
                        '에너지를 관리하는 일기장 앱',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        '매일의 감정을 기록하고 돌아보며\n자신의 마음을 이해하는 시간을 가져보세요.\n\n* 일기와 기록은 이 기기에만 저장됩니다.\n* 기분·에너지 분석을 위해 일기 본문이 EmoTune 분석 서버를 거쳐 Anthropic API로 전송됩니다. 서버는 본문을 저장하지 않고, 익명 사용 통계만 남깁니다.',
                        style: TextStyle(fontSize: 14),
                      ),
                      SizedBox(height: 12),
                      Text(
                        '기록을 자주 남기지 않으면 판단할 데이터가 부족해서 경고가 거의 뜨지 않습니다',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 16),
                      Text(
                        '© 2024 Paul Jack Kwon. All rights reserved.',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                );
                break;
            }
          },
          itemBuilder: (BuildContext context) => [
            PopupMenuItem<String>(
              value: '그래프',
              child: Row(
                children: [
                  Icon(
                    Icons.bar_chart,
                    color: Colors.grey.shade600,
                  ),
                  SizedBox(width: 8),
                  Text('에너지·기분 그래프'),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: '기분 분석',
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome,
                    color: Colors.grey.shade600,
                  ),
                  SizedBox(width: 8),
                  Text('기존 일기 기분 분석'),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: '일기 내보내기',
              child: Row(
                children: [
                  Icon(
                    Icons.upload_file,
                    color: Colors.grey.shade600,
                  ),
                  SizedBox(width: 8),
                  Text('일기 내보내기'),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: '백업/복원',
              child: Row(
                children: [
                  Icon(Icons.backup, color: Colors.grey.shade600),
                  SizedBox(width: 8),
                  Text('백업/복원'),
                ],
              ),
            ),
            PopupMenuItem<String>(
              key: UniqueKey(),
              value: '유용한 링크',
              child: Row(
                children: [
                  Icon(
                    Icons.link,
                    color: Colors.grey.shade600,
                  ),
                  SizedBox(width: 8),
                  Text('유용한 링크'),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: '설정',
              child: Row(
                children: [
                  Icon(
                    Icons.settings,
                    color: Colors.grey.shade600,
                  ),
                  SizedBox(width: 8),
                  Text('설정'),
                ],
              ),
            ),
            // iOS 1.0 심사 전까지 후원 메뉴 숨김 (결제 검증 전이라 테스트 모드만 동작)
            if (!Platform.isIOS)
              PopupMenuItem<String>(
                value: '후원',
                child: Row(
                  children: [
                    Icon(
                      Icons.favorite_border,
                      color: Colors.grey.shade600,
                    ),
                    SizedBox(width: 8),
                    Text('개발자 후원'),
                  ],
                ),
              ),
            PopupMenuItem<String>(
              value: '의견',
              child: Row(
                children: [
                  Icon(
                    Icons.chat_bubble_outline,
                    color: Colors.grey.shade600,
                  ),
                  SizedBox(width: 8),
                  Text('의견 보내기'),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: '정보',
              child: Row(
                children: [
                  Icon(
                    Icons.info,
                    color: Colors.grey.shade600,
                  ),
                  SizedBox(width: 8),
                  Text('정보'),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: '전체삭제',
              child: Row(
                children: [
                  Icon(
                    Icons.delete_forever,
                    color: Colors.red.shade700,
                  ),
                  SizedBox(width: 8),
                  Text('모든 데이터 삭제', style: TextStyle(color: Colors.red.shade700)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.mode_edit_outline),
            onPressed: () {
              _showAddDiaryDialog(context);
            },
            color: Colors.white.withOpacity(
                (_getDiariesForDay(_selectedDay).isEmpty &&
                        DateTime(_selectedDay.year, _selectedDay.month,
                                    _selectedDay.day)
                                .compareTo(DateTime(
                                    DateTime.now().year,
                                    DateTime.now().month,
                                    DateTime.now().day)) <=
                            0)
                    ? 1.0
                    : 0.2),
          ),
        ],
      ),
      // 세로/가로 화면 배치는 HomeLayout이 담당 (가로 화면 레이아웃 깨짐 방지)
      body: HomeLayout(
        calendar: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.grey.withOpacity(0.3),
                spreadRadius: 1,
                blurRadius: 5,
                offset: Offset(0, 3),
              ),
            ],
          ),
          padding: EdgeInsets.only(bottom: 10),
          child: TableCalendar(
            locale: 'ko_KR',
            firstDay: DateTime.utc(2000, 1, 1),
            lastDay: DateTime.utc(2100, 12, 31),
            focusedDay: _focusedDay,
            calendarFormat: _calendarFormat,
            availableCalendarFormats: const {
              CalendarFormat.month: '월',
              CalendarFormat.twoWeeks: '2주',
              CalendarFormat.week: '1주',
            },
            calendarStyle: CalendarStyle(
              todayDecoration: BoxDecoration(
                color: Colors.grey.shade400,
                shape: BoxShape.circle,
              ),
              selectedDecoration: BoxDecoration(
                color: Colors.grey.shade600,
                shape: BoxShape.circle,
              ),
              todayTextStyle: TextStyle(color: Colors.white),
              selectedTextStyle: TextStyle(color: Colors.white),
              markersAlignment: Alignment.bottomCenter,
              markerDecoration: BoxDecoration(
                color: Colors.black54,
                shape: BoxShape.circle,
              ),
              markerSize: 6.0,
              markersMaxCount: 1,
              outsideDaysVisible: true, // Show days outside current month
              cellMargin: EdgeInsets.all(6),
              markersOffset: PositionedOffset(bottom: 7),
            ),
            daysOfWeekHeight: 24,
            rowHeight: 40,
            selectedDayPredicate: (day) {
              return isSameDay(_selectedDay, day);
            },
            onDaySelected: (selectedDay, focusedDay) {
              setState(() {
                _selectedDay = selectedDay;
                _focusedDay = focusedDay;
              });
              _scrollToSelectedDay(selectedDay);
            },
            onFormatChanged: (format) {
              setState(() {
                _calendarFormat = format;
              });
            },
            eventLoader: (day) {
              return _getDiariesForDay(day);
            },
            calendarBuilders: CalendarBuilders(
              headerTitleBuilder: (context, day) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    DropdownButton<DateTime>(
                      value: DateTime(day.year, day.month),
                      items: List.generate(12, (index) {
                        final month = DateTime(day.year, index + 1);
                        return DropdownMenuItem(
                          value: month,
                          child: Text('${month.year}년 ${month.month}월'),
                        );
                      }),
                      onChanged: (date) {
                        if (date != null) {
                          setState(() {
                            _focusedDay = date;
                          });
                        }
                      },
                      underline: Container(), // Remove underline
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: 17,
                      ),
                    ),
                  ],
                );
              },
              markerBuilder: (context, date, events) {
                if (events.isNotEmpty) {
                  return Container(
                    margin: const EdgeInsets.only(
                        top: 4), // Add margin to prevent cutoff
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black54,
                    ),
                    width: 6.0,
                    height: 6.0,
                  );
                }
                return SizedBox.shrink();
              },
            ),
          ),
        ),
        warning: (_moodAlert != null && _moodAlert!.isActive)
            ? _buildMoodWarning(_moodAlert!)
            : null,
        list: ListView.builder(
          controller: _scrollController,
          itemCount: _sortedDates.length,
          itemBuilder: (context, index) {
            final date = _sortedDates[index];
            final diaries = _getDiariesForDay(date);
            return Dismissible(
              key: Key(diaries[0]['id'].toString()),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: EdgeInsets.symmetric(horizontal: 20),
                color: Colors.grey.shade400,
                child: Text('삭제',
                    style: TextStyle(fontSize: 20, color: Colors.white)),
              ),
              // 확인 창에서 '삭제'를 고른 경우에만 지움 (취소하면 카드가 제자리로 돌아옴)
              confirmDismiss: (direction) => _confirmDeleteDiary(date),
              onDismissed: (direction) {
                _deleteDiary(diaries[0]['id']);
              },
              child: Padding(
                padding: const EdgeInsets.all(8.0),
                child: GestureDetector(
                  onTap: () =>
                      _showEditDiaryDialog(context, diaries[0]['id'], date),
                  child: Card(
                    color: Colors.grey.shade200,
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // 좁은 화면·큰 글꼴에서 오른쪽 에너지 표시와 겹쳐 넘치지 않도록
                              // 날짜는 남은 폭만 쓰고, 모자라면 '…'로 줄임
                              Flexible(
                                child: Text(
                                  '${date.year}년 ${date.month}월 ${date.day}일',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w400),
                                ),
                              ),
                              SizedBox(width: 8),
                              if (diaries.isNotEmpty)
                                _buildEntryBadge(diaries[0]),
                            ],
                          ),
                          SizedBox(height: 12),
                          SizedBox(
                            height: diaryCardHeight -
                                70 -
                                (_hasScoreLine(diaries[0])
                                    ? _aiBadgeHeight
                                    : 0),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    child: Text(
                                      diaries[0]['content'],
                                      style: GoogleFonts.nanumMyeongjo(
                                        fontSize: 14,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// 달력에서 오늘을 선택하고 일기 카드 목록을 오늘로 이동.
  /// 오늘 일기가 없으면 가장 최근 일기(목록 맨 끝)로 이동합니다.
  void _jumpToToday() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() {
      _selectedDay = today;
      _focusedDay = today;
    });
    final hasToday = _sortedDates.any((d) => isSameDay(d, today));
    if (hasToday) {
      _scrollToSelectedDay(today);
    } else if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _scrollToSelectedDay(DateTime selectedDay) {
    if (_sortedDates.isEmpty) return;

    final double cardTotalHeight = 224; // 전체 높이

    final index = _sortedDates.indexWhere((date) =>
        date.year == selectedDay.year &&
        date.month == selectedDay.month &&
        date.day == selectedDay.day);

    if (index != -1) {
      _scrollController.animateTo(
        index * cardTotalHeight,
        duration: Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  Future<void> _showAddDiaryDialog(BuildContext context) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final selectedDate =
        DateTime(_selectedDay.year, _selectedDay.month, _selectedDay.day);

    // 선택된 날짜가 오늘보다 미래인 경우에만 스낵바 표시
    if (selectedDate.isAfter(today)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('미래 날짜에는 일기를 작성할 수 없습니다'),
          backgroundColor: Colors.grey.shade600,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    // 선택된 날짜의 일기 확인
    var diaries = _getDiariesForDay(_selectedDay);

    if (diaries.isNotEmpty) {
      // 이미 일기가 존재하는 경우 스낵바 표시
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('이미 작성된 일기가 있습니다'),
          backgroundColor: Colors.grey.shade600,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    _contentController.clear();
    _selectedEmotion = '보통';

    final pick = await showDialog<EnergyPick>(
      context: context,
      builder: (context) => EnergyPickerDialog(initialLevel: _selectedEmotion),
    );
    if (pick == null || !mounted) return;

    if (pick.useAi) {
      await _openAiWritePage();
      return;
    }

    // 직접 기록: 고른 에너지로 작성 화면 열기
    _selectedEmotion = pick.level!;
    // 키가 있으면 저장 때 기분 분석을 위해 본문이 전송되므로 안내 표시
    final sendsText = await _aiAvailable();
    if (!mounted) return;
    Navigator.push(
      this.context,
      MaterialPageRoute(
        builder: (context) => DiaryWritePage(
          contentController: _contentController,
          onSave: _addOrUpdateDiary,
          sendsTextForMood: sendsText,
        ),
      ),
    );
  }

  /// AI 자동 기록용 작성 화면 열기.
  /// API 키가 없으면 작성 화면 대신 설정 화면으로 안내합니다.
  Future<void> _openAiWritePage() async {
    if (!await _aiAvailable()) {
      if (!mounted) return;
      final goSettings = await showDialog<bool>(
        context: this.context,
        builder: (context) => AlertDialog(
          title: Text('API 키가 필요합니다'),
          content: Text('AI 자동 기록을 사용하려면 설정에서 Anthropic API 키를 먼저 입력해 주세요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('취소'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('설정으로 이동'),
            ),
          ],
        ),
      );
      if (goSettings == true && mounted) {
        Navigator.push(
          this.context,
          MaterialPageRoute(builder: (context) => SettingsPage()),
        );
      }
      return;
    }

    if (!mounted) return;
    Navigator.push(
      this.context,
      MaterialPageRoute(
        builder: (context) => DiaryWritePage(
          contentController: _contentController,
          onSave: _addDiaryWithAi,
          aiMode: true,
        ),
      ),
    );
  }

  Future<void> _showEditDiaryDialog(
      BuildContext context, int id, DateTime cardDate) async {
    final diary = _diaryEntries[cardDate]?.firstWhere((d) => d['id'] == id);
    if (diary == null) return;

    _contentController.text = diary['content'];
    final originalEmotion =
        MoodAnalyzer.normalizeEmotion(diary['emotion'] as String);
    final isAi = diary['source'] == EntrySource.ai;

    final newEmotion = await showDialog<String>(
      context: context,
      builder: (context) => EditDiaryDialog(
        controller: _contentController,
        initialEmotion: originalEmotion,
        // AI 기록이면 분석 점수와, 에너지를 직접 바꾸면 어떻게 되는지 안내
        aiInfo: isAi
            ? 'AI 분석 기록 · 에너지 ${diary['energy']} / 기분 ${diary['mood']}\n'
                '저장하면 AI가 다시 분석해 점수를 갱신합니다.\n'
                '에너지를 직접 바꾸면 직접 기록으로 바뀌고, 기분 점수만 갱신합니다.'
            : (MoodAnalyzer.isRecorded(originalEmotion)
                ? null
                : '에너지가 아직 기록되지 않은 일기입니다. 그날의 에너지를 골라 주세요.'),
      ),
    );
    if (newEmotion == null) return; // 취소

    await _updateDiaryContent(
      id,
      newEmotion,
      isAi: isAi,
      // AI 기록인데 에너지를 바꿨으면 직접 기록으로 전환
      switchToManual: isAi && newEmotion != originalEmotion,
    );
  }

  // 스와이프로 일기 삭제 기능 추가 후 필요 없어진 코드
  /// 일기 삭제 확인. 삭제는 되돌릴 수 없으므로 밀어서 지울 때 한 번 더 묻습니다.
  /// 삭제를 고르면 true, 취소하거나 창 밖을 누르면 false
  Future<bool> _confirmDeleteDiary(DateTime date) async {
    final confirmed = await showDialog<bool>(
      context: this.context,
      builder: (context) => AlertDialog(
        title: Text('일기를 삭제할까요?'),
        content: Text(
          '${date.year}년 ${date.month}월 ${date.day}일 일기를 삭제합니다.\n'
          '삭제한 일기는 되돌릴 수 없습니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red.shade700),
            child: Text('삭제'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// 일기 내보내기: 시작·끝 날짜를 고르면 그 구간(양 끝 포함)의 일기만 텍스트 파일로 저장
  Future<void> _exportDiaries() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dates = _sortedDates;
    final firstDay = dates.isEmpty
        ? today
        : DateTime(dates.first.year, dates.first.month, dates.first.day);
    // 날짜 선택 가능 범위: 첫 일기 ~ 오늘 (미래 날짜 일기가 있으면 그 날까지)
    final lastDay = dates.isEmpty || !dates.last.isAfter(today)
        ? today
        : DateTime(dates.last.year, dates.last.month, dates.last.day);

    final range = await showDialog<DateTimeRange>(
      context: this.context,
      builder: (context) {
        var start = firstDay;
        var end = lastDay;
        String fmt(DateTime d) => '${d.year}년 ${d.month}월 ${d.day}일';
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> pick(bool isStart) async {
              final picked = await showDatePicker(
                context: context,
                initialDate: isStart ? start : end,
                firstDate: firstDay,
                lastDate: lastDay,
              );
              if (picked == null) return;
              setDialogState(() {
                if (isStart) {
                  start = picked;
                  if (end.isBefore(start)) end = start;
                } else {
                  end = picked;
                  if (start.isAfter(end)) start = end;
                }
              });
            }

            return AlertDialog(
              title: Text('일기 내보내기'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('내보낼 기간을 고르세요 (시작일·끝일 포함)'),
                  SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.event),
                    title: Text('시작 날짜'),
                    subtitle: Text(fmt(start)),
                    onTap: () => pick(true),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.event),
                    title: Text('끝 날짜'),
                    subtitle: Text(fmt(end)),
                    onTap: () => pick(false),
                  ),
                  SizedBox(height: 8),
                  Text(
                    DownloadSaver.isSupported
                        ? '텍스트 파일로 휴대폰의 다운로드 폴더에 저장합니다. '
                            '다운로드 폴더는 파일 관리자 등 다른 앱에서도 볼 수 있습니다.'
                        : '텍스트 파일로 내보냅니다.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text('취소'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context)
                      .pop(DateTimeRange(start: start, end: end)),
                  child: Text('내보내기'),
                ),
              ],
            );
          },
        );
      },
    );

    if (range != null) {
      // 끝 날짜 하루 전체를 포함하도록 다음 날 0시 미만으로 비교
      final endExclusive = range.end.add(Duration(days: 1));
      final allDiaries =
          (await _database.query('diaries', orderBy: 'date ASC')).where((d) {
        final date = DateTime.parse(d['date'] as String);
        return !date.isBefore(range.start) && date.isBefore(endExclusive);
      }).toList();
      if (allDiaries.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(content: Text('선택한 기간에는 일기가 없습니다')),
        );
        return;
      }

      String fmt(DateTime d) => '${d.year}년 ${d.month}월 ${d.day}일';
      final StringBuffer buffer = StringBuffer();
      buffer.writeln('=== EmoTune 일기장 ===');
      buffer.writeln('기간: ${fmt(range.start)} ~ ${fmt(range.end)} '
          '(${allDiaries.length}편)\n');

      for (var diary in allDiaries) {
        final date = DateTime.parse(diary['date'] as String);
        final dateStr = '${date.year}년 ${date.month}월 ${date.day}일';
        final emotion = diary['emotion'] as String;
        final content = diary['content'] as String;

        buffer.writeln('날짜: $dateStr');
        buffer.writeln('에너지 수준: $emotion');
        // AI가 매긴 1~10 점수도 함께 기록
        if (diary['source'] == EntrySource.ai) {
          buffer.writeln('AI 분석: 에너지 ${diary['energy']} / 기분 ${diary['mood']}');
        } else if (diary['mood'] != null) {
          buffer.writeln('AI 분석: 기분 ${diary['mood']}');
        }
        buffer.writeln('내용:');
        buffer.writeln(content);
        buffer.writeln('\n${'-' * 40}\n');
      }

      await _saveExportFile(
        fileName: 'emotune_diary_${_getFormattedDateTime()}.txt',
        bytes: utf8.encode(buffer.toString()), // 한글이 깨지지 않도록 UTF-8
        mimeType: 'text/plain',
        shareText: 'EmoTune 일기 내보내기',
        doneMessage: '일기 ${allDiaries.length}편을 저장했습니다',
      );
    }
  }

  /// 내보내기·백업 파일 저장 (공통).
  ///
  /// - Android: 휴대폰의 기본 다운로드(Download) 폴더에 저장하고 저장 위치를 알려줌
  /// - 그 외(iOS 등 다운로드 폴더가 없는 기기): 앱 전용 폴더에 저장한 뒤 공유 창을 띄움
  Future<void> _saveExportFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required String shareText,
    required String doneMessage,
  }) async {
    try {
      final String message;
      if (DownloadSaver.isSupported) {
        final savedPath = await DownloadSaver.save(
          fileName: fileName,
          bytes: bytes,
          mimeType: mimeType,
        );
        message = '$doneMessage\n위치: $savedPath';
      } else {
        final docsDir = await getApplicationDocumentsDirectory();
        final file = File(join(docsDir.path, fileName));
        await file.writeAsBytes(bytes);
        await Share.shareXFiles([XFile(file.path)], text: shareText);
        message = doneMessage;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.grey.shade600,
          duration: Duration(seconds: 4),
        ),
      );
    } catch (e) {
      debugPrint('Save file error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text(e is DownloadSaveException
              ? e.message
              : '파일 저장 중 오류가 발생했습니다: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// 모든 데이터 삭제 전에 한 번 더 확인합니다.
  Future<void> _confirmEraseAllData() async {
    final confirmed = await showDialog<bool>(
      context: this.context,
      builder: (dialogContext) => AlertDialog(
        title: Text('모든 데이터를 삭제할까요?'),
        content: Text(
          '다음 내용이 이 기기에서 영구적으로 삭제됩니다.\n\n'
          '• 모든 일기와 에너지·기분 기록\n'
          '• 앱 안에 만들어 둔 백업 사본\n'
          '• Anthropic API 키와 설치 ID\n\n'
          '다운로드 폴더의 백업 파일은 지워지지 않습니다. '
          '지우기 전에 백업 파일을 저장해 두었는지 확인해 주세요.\n\n'
          '이 작업은 되돌릴 수 없습니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('모두 삭제', style: TextStyle(color: Colors.red.shade700)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _eraseAllData();
  }

  /// 앱 안의 모든 데이터를 지우고, 빈 상태로 다시 엽니다.
  Future<void> _eraseAllData() async {
    try {
      await DataEraser().eraseAll(_database);
      await _initializeDatabase();
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text('모든 데이터를 삭제했습니다. 다운로드 폴더의 백업 파일은 직접 지워 주세요.'),
          backgroundColor: Colors.grey.shade600,
          duration: Duration(seconds: 6),
        ),
      );
    } catch (e) {
      debugPrint('Erase error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text('데이터 삭제 중 오류가 발생했습니다: ${e.toString()}'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// 전화 앱(번호가 입력된 상태) 또는 브라우저를 엽니다.
  /// 전화는 사용자가 통화 버튼을 눌러야 걸립니다 (자동 발신은 별도 권한이 필요해 쓰지 않음).
  /// 열 수 있는 앱이 없으면(태블릿 등) 번호·주소를 안내합니다.
  Future<void> _openLink(Uri uri, String fallbackText) async {
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Open link error: $e');
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(content: Text('열 수 있는 앱이 없습니다. $fallbackText')),
      );
    }
  }

  void _showLinksDialog(BuildContext context) {
    Widget item(IconData icon, String label, Uri uri, String fallbackText) =>
        InkWell(
          onTap: () => _openLink(uri, fallbackText),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Row(
              children: [
                Icon(icon, color: Colors.black),
                SizedBox(width: 8),
                Expanded(
                  child: Text(label, style: TextStyle(color: Colors.black)),
                ),
              ],
            ),
          ),
        );

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('유용한 링크'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            item(Icons.phone, '자살예방 상담전화: 109', Uri(scheme: 'tel', path: '109'),
                '전화번호: 109'),
            item(Icons.phone, '국립정신건강센터: 1577-0199',
                Uri(scheme: 'tel', path: '1577-0199'), '전화번호: 1577-0199'),
            item(
              Icons.person,
              '개발자 블로그:\nhttps://brunch.co.kr/@pauljack',
              Uri.parse('https://brunch.co.kr/@pauljack'),
              '주소: https://brunch.co.kr/@pauljack',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('닫기'),
          ),
        ],
      ),
    );
  }

  void _checkMoodChanges() {
    final records = _diaryEntries.values
        .expand((list) => list)
        // 에너지 미기록 일기는 변동 판단에서 제외
        .where((row) => MoodAnalyzer.isRecorded(row['emotion'] as String))
        .map((row) => MoodRecord.fromEmotion(
              date: DateTime.parse(row['date'].toString()),
              emotion: row['emotion'] as String,
            ))
        .toList();

    final alert = MoodAnalyzer.evaluate(records);
    final wasActive = _moodAlert?.isActive ?? false;

    setState(() {
      _moodAlert = alert;
    });

    // 경고가 새로 활성화될 때만 소리 재생
    if (alert.isActive && !wasActive) {
      _audioPlayer.play(AssetSource('sounds/ring_drop.mp3'));
    }
  }

  // Add helper method for filename generation
  String _getFormattedDateTime() {
    final now = DateTime.now();
    return now.toString().replaceAll(RegExp(r'[^0-9]'), '');
  }

  // Update backup method
  Future<void> _backupDatabase() async {
    bool? confirm = await showDialog<bool>(
      context: this.context,
      builder: (context) => AlertDialog(
        title: Text('백업'),
        content: Text(DownloadSaver.isSupported
            ? '일기 데이터를 백업 파일(.db)로 휴대폰의 다운로드 폴더에 저장하시겠습니까?\n\n'
                '다운로드 폴더는 파일 관리자 등 다른 앱에서도 볼 수 있습니다. '
                '복원할 때 이 파일을 선택하면 됩니다.'
            : '데이터베이스를 백업하시겠습니까?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('확인'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final Uint8List bytes;
      try {
        // 현재 DB 파일 내용을 그대로 읽어 백업 파일로 저장
        final dbPath = join(await getDatabasesPath(), 'diary.db');
        bytes = await File(dbPath).readAsBytes();
      } catch (e) {
        debugPrint('Backup error: $e');
        if (!mounted) return;
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text('백업 중 오류가 발생했습니다: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      await _saveExportFile(
        fileName: 'emotune_diary_backup_${_getFormattedDateTime()}.db',
        bytes: bytes,
        // 형식이 정해지지 않은 파일로 저장해야 시스템이 확장자(.db)를 바꾸지 않음
        mimeType: 'application/octet-stream',
        shareText: 'EmoTune 일기 백업 파일',
        doneMessage: '백업 파일을 저장했습니다',
      );
    }
  }

  /// 복원 직전의 일기 DB를 새 백업 파일로 저장하고, 저장된 위치(이름)를 돌려줍니다.
  /// - Android: 다운로드 폴더 (일반 백업과 같은 곳이라 복원할 때 바로 고를 수 있음)
  /// - 그 외: 앱 전용 문서 폴더
  /// 실패하면 예외를 던져 복원을 멈추게 합니다.
  Future<String> _saveSafetyCopy(String dbPath) async {
    final bytes = await File(dbPath).readAsBytes();
    final fileName =
        'emotune_diary_backup_${_getFormattedDateTime()}_before_restore.db';
    if (DownloadSaver.isSupported) {
      try {
        return await DownloadSaver.save(
          fileName: fileName,
          bytes: bytes,
          mimeType: 'application/octet-stream',
        );
      } on DownloadSaveException catch (e) {
        throw Exception('복원 전 일기를 저장하지 못해 복원을 멈췄습니다. (${e.message})');
      }
    }
    final docsDir = await getApplicationDocumentsDirectory();
    final file = File(join(docsDir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    return fileName;
  }

  // Update restore method
  Future<void> _restoreDatabase() async {
    bool? confirm = await showDialog<bool>(
      context: this.context,
      builder: (context) => AlertDialog(
        title: Text('복원'),
        content: Text(DownloadSaver.isSupported
            ? '고른 백업 파일의 일기로 바꿉니다.\n\n'
                '바꾸기 전에 지금 일기를 다운로드 폴더에 새 백업 파일로 먼저 저장해 두니, '
                '필요하면 그 파일로 다시 복원할 수 있습니다.\n\n계속하시겠습니까?'
            : '고른 백업 파일의 일기로 바꿉니다.\n\n'
                '바꾸기 전에 지금 일기를 새 백업 파일로 먼저 저장해 둡니다.\n\n계속하시겠습니까?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('확인'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        // 사용자가 백업 파일을 직접 선택 (앱 전용 폴더 또는 다른 위치의 .db 파일)
        final picked = await FilePicker.pickFiles(type: FileType.any);
        final backupPath = picked.isEmpty ? null : picked.single.path;
        if (backupPath == null) return;

        // SQLite 파일은 'SQLite format 3\0'으로 시작함. 내보내기 .txt 등을 고르면 여기서 걸러냄
        final header = await File(backupPath)
            .openRead(0, 16)
            .fold<List<int>>([], (acc, chunk) => acc..addAll(chunk));
        if (String.fromCharCodes(header) != 'SQLite format 3\u0000') {
          throw Exception(
            '일기 백업 파일이 아닙니다. '
            'emotune_diary_backup_으로 시작하는 .db 파일을 선택해 주세요',
          );
        }

        // 기존 데이터를 닫기 전에 일기 테이블이 있는 실제 DB 파일인지 확인
        final checkDb = await openDatabase(backupPath, readOnly: true);
        final tables = await checkDb.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='diaries'",
        );
        await checkDb.close();
        if (tables.isEmpty) {
          throw Exception('일기 백업 파일이 아닙니다');
        }

        final dbPath = join(await getDatabasesPath(), 'diary.db');

        // 덮어쓰기 전에 지금 일기를 새 백업 파일로 남겨 둠.
        // 이름이 일반 백업과 같은 형식이라 나중에 이 파일로 다시 복원할 수 있음.
        // 저장에 실패하면 지금 일기를 잃지 않도록 복원을 멈춤.
        final safetyName = await _saveSafetyCopy(dbPath);

        await _database.close();
        // File.copy는 기존 파일을 덮어씀
        await File(backupPath).copy(dbPath);
        await _initializeDatabase();

        if (!mounted) return;
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text('데이터베이스가 복원되었습니다\n'
                '복원 전 일기는 새 백업 파일로 저장해 두었습니다: $safetyName'),
            backgroundColor: Colors.grey.shade600,
            duration: Duration(seconds: 6),
          ),
        );
      } catch (e) {
        debugPrint('Restore error: $e');
        if (!mounted) return;
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text('복원 중 오류가 발생했습니다: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
}

/// 일기 작성 화면 (직접 기록·AI 자동 기록 공통)
///
/// [onSave]는 저장에 성공하면 null, 실패하면 화면에 보여줄 오류 문구를 돌려줍니다.
/// 실패하면 화면을 닫지 않으므로 작성한 글이 그대로 남아 다시 시도할 수 있습니다.
class DiaryWritePage extends StatefulWidget {
  final TextEditingController contentController;
  final Future<String?> Function() onSave;

  /// true면 저장할 때 AI로 에너지/기분을 분석 (본문이 외부로 전송됨을 안내)
  final bool aiMode;

  /// 직접 기록에서 기분 분석을 위해 본문을 전송하는지 (API 키가 있을 때 true)
  final bool sendsTextForMood;

  const DiaryWritePage({
    required this.contentController,
    required this.onSave,
    this.aiMode = false,
    this.sendsTextForMood = false,
    super.key,
  });

  @override
  State<DiaryWritePage> createState() => _DiaryWritePageState();
}

class _DiaryWritePageState extends State<DiaryWritePage> {
  /// 저장(AI 분석) 진행 중 여부. 진행 중에는 중복 저장을 막음
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);

    final error = await widget.onSave();
    if (!mounted) return;

    // path 패키지의 최상위 context와 이름이 겹치므로 this.context로 명시
    if (error == null) {
      Navigator.pop(this.context);
      return;
    }
    setState(() => _saving = false);
    ScaffoldMessenger.of(this.context).showSnackBar(
      SnackBar(content: Text(error), backgroundColor: Colors.red.shade400),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.grey.shade500,
        foregroundColor: Colors.white,
        title: Text(widget.aiMode ? '일기 작성 (AI 자동 기록)' : '일기 작성'),
        actions: [
          _saving
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                )
              : TextButton(
                  onPressed: _save,
                  child: Text(
                    widget.aiMode ? 'AI 분석 후 저장' : '저장',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
        ],
      ),
      // 레이아웃 깨짐 방지: 키보드가 올라오거나 가로 화면이면 세로 공간이 매우 좁아지므로
      // 안내 문구는 남은 높이의 일부만 쓰고(넘치면 그 안에서 스크롤),
      // 입력칸은 나머지 공간을 채우며 내용이 길면 입력칸 안에서 스크롤됩니다.
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              // 저장할 때 본문이 외부로 전송된다는 사실을 입력 화면에 명시
              if (widget.aiMode || widget.sendsTextForMood) ...[
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: constraints.maxHeight * 0.35,
                  ),
                  child: SingleChildScrollView(
                    child:
                        PrivacyNotice(compact: true, moodOnly: !widget.aiMode),
                  ),
                ),
                SizedBox(height: 8),
              ],
              Expanded(
                child: TextField(
                  controller: widget.contentController,
                  // 남은 공간을 꽉 채우는 입력칸 (expands는 minLines/maxLines가 null이어야 함)
                  expands: true,
                  maxLines: null,
                  minLines: null,
                  textAlignVertical: TextAlignVertical.top,
                  enabled: !_saving,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: '일기를 작성해주세요...',
                    hintStyle: TextStyle(
                      color: Colors.grey.shade400,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// 경고 메시지 위젯 (심각도에 따라 색상만 달라지고, 레이아웃은 기존과 동일)
Widget _buildMoodWarning(MoodAlert alert) {
  final isSevere = alert.level == MoodAlertLevel.severe;
  final accent = isSevere ? Colors.red : Colors.orange.shade800;
  final background = isSevere ? Colors.red.shade50 : Colors.orange.shade50;
  final border = isSevere ? Colors.red.shade200 : Colors.orange.shade200;
  final title = isSevere ? '급격한 에너지 수준 변화가 감지되었습니다' : '에너지 수준 변화가 감지되었습니다';

  return Container(
    margin: EdgeInsets.all(8),
    padding: EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.warning_amber, color: accent),
            SizedBox(width: 8),
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: accent,
              ),
            ),
          ],
        ),
        SizedBox(height: 8),
        // 판단 근거 (어떤 규칙에 걸렸는지)
        Text(
          alert.reasons.map((r) => '• $r').join('\n'),
          style: TextStyle(fontSize: 14),
        ),
        SizedBox(height: 8),
        Text(
          '도움이 필요하시다면:\n'
          '• 자살예방상담전화: 109\n'
          '• 국립정신건강센터 상담: 1577-0199\n'
          '• 가까운 정신건강복지센터를 방문해보세요',
          style: TextStyle(fontSize: 14),
        ),
      ],
    ),
  );
}
