// graph_dialog.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'daily_aggregator.dart';
import 'energy_scale.dart';

/// 그래프에 그릴 계열 하나의 정보
class _Series {
  const _Series(this.name, this.color, this.valueOf, {required this.isTrend});

  final String name;
  final Color color;
  final double? Function(DailyPoint) valueOf;

  /// true = 7일 이동평균 곡선, false = 그날 기록 점(선 없음)
  final bool isTrend;
}

/// 에너지·기분 그래프 다이얼로그.
///
/// - 굵은 곡선: 에너지, 기분 각각의 7일 이동평균 (흐름)
/// - 옅은 점:  그날그날의 실제 기록
///
/// 에너지(직접 고른 값)와 기분(AI가 글에서 추정한 값)은 서로 다른 것을 잰 값이라
/// 둘을 합친 평균선은 그리지 않습니다.
///
/// [diaryEntries]는 diaries 테이블 행 목록입니다. 날짜별 평균·이동평균은
/// [DailyAggregator]가 처리하므로 여기서는 화면 표시만 담당합니다.
class MoodGraphDialog extends StatefulWidget {
  const MoodGraphDialog({super.key, required this.diaryEntries});

  final List<Map<String, dynamic>> diaryEntries;

  @override
  State<MoodGraphDialog> createState() => _MoodGraphDialogState();
}

class _MoodGraphDialogState extends State<MoodGraphDialog> {
  final GlobalKey _graphKey = GlobalKey();

  /// 한 페이지에 보여줄 날 수 (2주)
  static const int _pageDays = 14;

  /// 아래쪽 날짜 라벨 간격(일). 페이지 끝 날짜부터 거꾸로 셈
  static const int _labelEvery = 2;

  /// 그날 기록을 나타내는 점 크기
  static const double _dotRadius = 3.5;

  static final Color _energyColor = Colors.green.shade600;
  static final Color _moodColor = Colors.blue.shade600;

  // 계열 정의. 순서가 곧 그리는 순서입니다 (점을 먼저 그려 곡선 아래에 깔리게 함).
  static final List<_Series> _series = [
    _Series('에너지 기록', _energyColor, (p) => p.energy, isTrend: false),
    _Series('기분 기록', _moodColor, (p) => p.mood, isTrend: false),
    _Series('에너지 7일 평균', _energyColor, (p) => p.energy, isTrend: true),
    _Series('기분 7일 평균', _moodColor, (p) => p.mood, isTrend: true),
  ];

  /// 이동평균 기간(일)
  static const int _windowDays = 7;

  /// 창을 연 날 (시각 제거). 창이 열려 있는 동안 자정이 지나도 페이지가 흔들리지 않게 고정
  late final DateTime _today;

  /// 기록이 있는 가장 오래된 날부터 오늘까지의 날짜별 값과 7일 이동평균
  late final List<DailyPoint> _daily;
  late final List<DailyPoint> _trend;

  /// 페이지 수. 마지막 페이지(= _pageCount - 1)가 오늘이 끝나는 2주
  late final int _pageCount;

  late final PageController _pageController;

  /// 지금 보고 있는 페이지 (0 = 가장 오래된 2주)
  late int _pageIndex;

  bool get _onTodayPage => _pageIndex == _pageCount - 1;

  @override
  void initState() {
    super.initState();
    _today = DailyAggregator.dateOnly(DateTime.now());

    final records =
        widget.diaryEntries.map((row) => ScoreRecord.fromRow(row)).toList();
    // 오늘 이후 날짜(잘못 저장된 기록)는 aggregate에서 빠지므로, 시작일도 오늘까지만 봄
    DateTime? oldest;
    for (final r in records) {
      final day = DailyAggregator.dateOnly(r.date);
      if (day.isAfter(_today)) continue;
      if (oldest == null || day.isBefore(oldest)) oldest = day;
    }
    final first = oldest ?? _today;

    // 전체 기간을 한 번에 집계. 첫 기록 날도 이동평균 계산에 문제없음
    _daily = DailyAggregator.aggregate(records, from: first, to: _today);
    _trend = DailyAggregator.movingAverage(_daily, windowDays: _windowDays);

    final spanDays = _daysBetween(first, _today) + 1;
    _pageCount = (spanDays + _pageDays - 1) ~/ _pageDays;
    _pageIndex = _pageCount - 1;
    _pageController = PageController(initialPage: _pageIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  static int _daysBetween(DateTime from, DateTime to) =>
      // 서머타임 등으로 23/25시간인 날이 있어도 반올림으로 정확한 일수를 얻음
      (to.difference(from).inHours / 24).round();

  /// [page]의 마지막 날. 마지막 페이지는 오늘, 한 페이지 앞은 14일 전...
  DateTime _pageEnd(int page) =>
      _today.subtract(Duration(days: (_pageCount - 1 - page) * _pageDays));

  /// [page]의 첫날 (그래프 x=0)
  DateTime _pageStart(int page) =>
      _pageEnd(page).subtract(const Duration(days: _pageDays - 1));

  /// 페이지 기간 표시. 예) 2026.12.1 – 12.14
  String _pageRangeText(int page) {
    final s = _pageStart(page);
    final e = _pageEnd(page);
    final end = s.year == e.year
        ? '${e.month}.${e.day}'
        : '${e.year}.${e.month}.${e.day}';
    return '${s.year}.${s.month}.${s.day} – $end';
  }

  void _goToPage(int page) {
    if (page < 0 || page >= _pageCount) return;
    // 멀리 떨어진 페이지는 여러 장을 넘기는 애니메이션 대신 바로 이동
    if ((page - _pageIndex).abs() > 2) {
      _pageController.jumpToPage(page);
    } else {
      _pageController.animateToPage(
        page,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _captureAndShareGraph() async {
    try {
      final boundary =
          _graphKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);

      if (byteData != null) {
        final tempDir = await getTemporaryDirectory();
        final file = File('${tempDir.path}/mood_graph.png');
        await file.writeAsBytes(byteData.buffer.asUint8List());

        await Share.shareXFiles(
          [XFile(file.path)],
          text: 'EmoTune 에너지·기분 변화 그래프',
        );
      }
    } catch (e) {
      debugPrint('Error capturing graph: $e');
    }
  }

  /// [page] 기간의 그래프. 기록이 없으면 안내 문구
  Widget _buildPage(int page) {
    final start = _pageStart(page);
    final end = _pageEnd(page);
    bool inPage(DailyPoint p) =>
        !p.date.isBefore(start) && !p.date.isAfter(end);
    // 날짜 → x 좌표 (페이지 첫날로부터 며칠째인지)
    double xOf(DateTime day) => _daysBetween(start, day).toDouble();

    // 계열마다 값이 있는 날만 점으로 만듦. 값이 하나도 없는 계열은 그리지 않음
    final bars = <LineChartBarData>[];
    final barSeries = <_Series>[]; // bars와 같은 순서 (툴팁에서 사용)
    for (final s in _series) {
      final source = s.isTrend ? _trend : _daily;
      final spots = [
        for (final p in source)
          if (inPage(p) && s.valueOf(p) != null)
            FlSpot(xOf(p.date), s.valueOf(p)!),
      ];
      if (spots.isEmpty) continue;
      barSeries.add(s);
      bars.add(s.isTrend
          ? _trendBar(s, _breakAtGaps(spots))
          : _dailyDotsBar(s, spots));
    }

    if (bars.isEmpty) {
      return const Center(child: Text('이 기간에는 기록이 없습니다'));
    }
    return LineChart(_chartData(bars, barSeries, page));
  }

  @override
  Widget build(BuildContext context) {
    // 레이아웃 깨짐 방지: 창 높이를 고정하지 않고 내용 전체를 스크롤 가능하게 하며,
    // 그래프 높이만 화면 크기에 맞춰 정합니다. (가로 화면에서 고정 높이 창이 넘치던 문제)
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;
    final chartHeight = isLandscape
        ? (size.height * 0.6).clamp(160.0, 400.0)
        : (size.height * 0.4).clamp(220.0, 420.0);

    return Dialog(
      insetPadding: isLandscape
          ? const EdgeInsets.symmetric(horizontal: 32, vertical: 8)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  // 버튼 자리를 뺀 나머지 폭만 사용하고, 길면 줄바꿈 (오버플로우 방지)
                  Expanded(
                    child: Text(
                      '에너지·기분 변화',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.file_upload_outlined),
                    color: Colors.black,
                    onPressed: _captureAndShareGraph,
                    tooltip: '그래프 내보내기',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // 2주 단위 이동: 좌우로 밀거나 화살표 버튼
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    tooltip: '이전 2주',
                    onPressed:
                        _pageIndex > 0 ? () => _goToPage(_pageIndex - 1) : null,
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        const Text(
                          '2주간 변화',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          _pageRangeText(_pageIndex),
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    tooltip: '다음 2주',
                    onPressed:
                        _onTodayPage ? null : () => _goToPage(_pageIndex + 1),
                  ),
                ],
              ),
              if (!_onTodayPage)
                TextButton.icon(
                  onPressed: () => _goToPage(_pageCount - 1),
                  icon: const Icon(Icons.today, size: 18),
                  label: const Text('오늘 날짜로 돌아가기'),
                ),
              const SizedBox(height: 12),
              RepaintBoundary(
                key: _graphKey,
                child: Container(
                  color: Colors.white, // 이미지로 내보낼 때 배경이 투명해지지 않도록
                  padding: const EdgeInsets.only(right: 8, top: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildLegend(),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: chartHeight,
                        // 왼쪽 = 과거, 오른쪽 = 최근. 처음엔 오늘이 끝나는 2주
                        child: PageView.builder(
                          controller: _pageController,
                          itemCount: _pageCount,
                          onPageChanged: (i) => setState(() => _pageIndex = i),
                          itemBuilder: (context, page) => _buildPage(page),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '곡선은 최근 7일(그날 포함) 기록의 평균, 옅은 점은 그날 기록입니다. '
                '에너지는 직접 고른 값, 기분은 AI가 일기 본문을 읽고 매긴 1~10점을 '
                '5단계로 바꾼 값입니다(1-2 매우 낮음 … 9-10 매우 높음). '
                '서로 다른 것을 잰 값이라 둘을 합친 평균은 내지 않습니다. '
                '기분 값이 없는 날은 기분이 비어 있습니다 (메뉴 > 기존 일기 기분 분석).',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('닫기'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 기록 없는 날이 이 일수보다 길게 이어지면 추세선을 끊음
  static const int _maxGapDays = 3;

  /// 이웃한 기록 사이에 빈 날이 [_maxGapDays]일보다 많으면 그 사이에
  /// [FlSpot.nullSpot]을 넣어 선을 끊습니다. 없는 기간의 값을 직선으로
  /// 지어내 보이지 않게 하고, 기록이 빈 기간을 빈칸으로 드러내기 위함입니다.
  static List<FlSpot> _breakAtGaps(List<FlSpot> spots) {
    final result = <FlSpot>[];
    for (final spot in spots) {
      if (result.isNotEmpty && spot.x - result.last.x - 1 > _maxGapDays) {
        result.add(FlSpot.nullSpot);
      }
      result.add(spot);
    }
    return result;
  }

  /// 7일 이동평균: 부드러운 굵은 곡선 (점 없음)
  LineChartBarData _trendBar(_Series s, List<FlSpot> spots) => LineChartBarData(
        spots: spots,
        // preventCurveOverShooting: 곡선이 실제 값보다 위/아래로 튀어나가
        // '매우 높음' 위나 '매우 낮음' 아래로 넘어가 보이는 것을 막음
        isCurved: true,
        curveSmoothness: 0.35,
        preventCurveOverShooting: true,
        color: s.color,
        barWidth: 3,
        dotData: const FlDotData(show: false),
      );

  /// 그날 기록: 선은 투명하게 하고 옅은 점만 표시
  LineChartBarData _dailyDotsBar(_Series s, List<FlSpot> spots) =>
      LineChartBarData(
        spots: spots,
        color: Colors.transparent,
        barWidth: 1,
        dotData: FlDotData(
          show: true,
          getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
            radius: _dotRadius,
            color: s.color.withValues(alpha: 0.35),
            strokeWidth: 0,
          ),
        ),
      );

  LineChartData _chartData(
    List<LineChartBarData> bars,
    List<_Series> barSeries,
    int page,
  ) {
    const maxX = _pageDays - 1.0;
    final start = _pageStart(page);
    final isTodayPage = page == _pageCount - 1;

    return LineChartData(
      minX: 0,
      maxX: maxX,
      // 세로축 = 5단계 (1 매우 낮음 ~ 5 매우 높음).
      // 양 끝에 여백을 둬서 맨 위/아래 점이 테두리에 잘리지 않게 함
      minY: EnergyScale.minStep - 0.3,
      maxY: EnergyScale.maxStep + 0.3,
      gridData: FlGridData(
        show: true,
        horizontalInterval: 1,
        // 여백 위치(0.7, 5.3)가 아니라 정수 단계에만 가로선 표시
        checkToShowHorizontalLine: (value) => value == value.roundToDouble(),
      ),
      borderData: FlBorderData(show: true),
      lineBarsData: bars,
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          // 기본 배경(청회색)에 초록·파랑 글자는 잘 안 보여서
          // 흰 배경 + 진한 글자로 바꾸고, 계열 색은 앞의 점으로만 표시
          tooltipBgColor: Colors.white,
          tooltipBorder: BorderSide(color: Colors.grey.shade400),
          tooltipRoundedRadius: 8,
          maxContentWidth: 200,
          fitInsideHorizontally: true,
          fitInsideVertically: true,
          getTooltipItems: (spots) => spots.map((spot) {
            final s = barSeries[spot.barIndex];
            // 그날 기록이 정수면 단계 이름(예: 기분 기록 높음),
            // 7일 평균이나 같은 날 여러 기록의 평균은 숫자(예: 에너지 7일 평균 3.4)
            final isStep = !s.isTrend && spot.y == spot.y.roundToDouble();
            final label = isStep
                ? '${s.name} ${EnergyScale.stepLabels[spot.y.round() - 1]}'
                : '${s.name} ${spot.y.toStringAsFixed(1)}';
            return LineTooltipItem(
              '',
              const TextStyle(fontSize: 13),
              textAlign: TextAlign.left,
              children: [
                TextSpan(text: '● ', style: TextStyle(color: s.color)),
                TextSpan(
                  text: label,
                  style: TextStyle(
                    color: Colors.grey.shade900,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles:
            const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            interval: 1,
            reservedSize: 52,
            // 정수 단계에만 이름 표시 (축 끝 여백 값에는 표시하지 않음)
            getTitlesWidget: (value, meta) {
              final step = value.round();
              if (value != step.toDouble() ||
                  step < EnergyScale.minStep ||
                  step > EnergyScale.maxStep) {
                return const SizedBox.shrink();
              }
              return Text(
                EnergyScale.stepLabels[step - 1],
                style: const TextStyle(fontSize: 10),
              );
            },
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            interval: 1,
            reservedSize: 28,
            getTitlesWidget: (value, meta) {
              final x = value.round();
              // 마지막 칸은 항상 표시, 나머지는 간격에 맞을 때만
              final isLast = x == maxX.round();
              final fromEnd = maxX.round() - x;
              if (!isLast && fromEnd % _labelEvery != 0) {
                return const SizedBox.shrink();
              }
              final date = DateTime(start.year, start.month, start.day + x);
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  isLast && isTodayPage ? '오늘' : '${date.month}/${date.day}',
                  style: const TextStyle(fontSize: 10),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// 범례 (색 = 선 종류)
  /// 범례: 색 = 항목(에너지/기분), 모양 = 선(7일 평균)/점(그날 기록)
  Widget _buildLegend() {
    Widget item(Color color, String name) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 16, height: 3, color: color),
            const SizedBox(width: 4),
            Text(name, style: const TextStyle(fontSize: 12)),
          ],
        );

    return Wrap(
      spacing: 16,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        item(_energyColor, '에너지'),
        item(_moodColor, '기분'),
        Text(
          '선: 7일 평균 · 점: 그날 기록',
          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
        ),
      ],
    );
  }
}
