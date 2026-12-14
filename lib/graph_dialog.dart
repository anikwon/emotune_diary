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

/// 그래프 표시 범위
enum GraphRange {
  twoWeeks(14, '최근 2주', labelEvery: 2, dotRadius: 3.5),
  threeMonths(90, '최근 3개월', labelEvery: 15, dotRadius: 2);

  const GraphRange(
    this.days,
    this.label, {
    required this.labelEvery,
    required this.dotRadius,
  });

  /// 오늘을 포함해 보여줄 날 수
  final int days;

  /// 토글 버튼에 표시할 이름
  final String label;

  /// 아래쪽 날짜 라벨 간격(일). 라벨이 겹치지 않도록 기간이 길수록 넓게
  final int labelEvery;

  /// 그날 기록을 나타내는 점 크기. 3개월(최대 90개)은 점이 빽빽하므로 작게
  final double dotRadius;
}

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

  /// 처음 열 때 기본 범위: 최근 2주
  GraphRange _range = GraphRange.twoWeeks;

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

  /// 오늘 날짜 (시각 제거)
  DateTime get _today => DailyAggregator.dateOnly(DateTime.now());

  /// 그래프 x=0 에 해당하는 날짜
  DateTime get _rangeStart => _today.subtract(Duration(days: _range.days - 1));

  /// 날짜별 값(daily)과 7일 이동평균(trend)을 계산해, 표시 범위 안의 것만 돌려줍니다.
  ({List<DailyPoint> daily, List<DailyPoint> trend}) _points() {
    final records =
        widget.diaryEntries.map((row) => ScoreRecord.fromRow(row)).toList();

    // 범위 첫날의 이동평균에도 그 이전 6일 기록이 반영되도록 6일 앞에서부터 집계
    final daily = DailyAggregator.aggregate(
      records,
      from: _rangeStart.subtract(const Duration(days: _windowDays - 1)),
      to: _today,
    );
    final trend = DailyAggregator.movingAverage(daily, windowDays: _windowDays);

    bool inRange(DailyPoint p) => !p.date.isBefore(_rangeStart);
    return (
      daily: daily.where(inRange).toList(),
      trend: trend.where(inRange).toList(),
    );
  }

  /// 날짜 → x 좌표 (범위 시작일로부터 며칠째인지)
  double _xOf(DateTime day) =>
      // 서머타임 등으로 23/25시간인 날이 있어도 반올림으로 정확한 일수를 얻음
      (day.difference(_rangeStart).inHours / 24).roundToDouble();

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

  @override
  Widget build(BuildContext context) {
    final points = _points();
    final maxX = (_range.days - 1).toDouble();

    // 계열마다 값이 있는 날만 점으로 만듦. 값이 하나도 없는 계열은 그리지 않음
    final bars = <LineChartBarData>[];
    final barSeries = <_Series>[]; // bars와 같은 순서 (툴팁에서 사용)
    for (final s in _series) {
      final source = s.isTrend ? points.trend : points.daily;
      final spots = [
        for (final p in source)
          if (s.valueOf(p) != null) FlSpot(_xOf(p.date), s.valueOf(p)!),
      ];
      if (spots.isEmpty) continue;
      barSeries.add(s);
      bars.add(s.isTrend
          ? _trendBar(s, _breakAtGaps(spots))
          : _dailyDotsBar(s, spots));
    }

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
              // 주/월 토글
              SegmentedButton<GraphRange>(
                segments: [
                  for (final r in GraphRange.values)
                    ButtonSegment(
                      value: r,
                      label: Text(r.label),
                    ),
                ],
                selected: {_range},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _range = s.first),
                // 앱 테마의 짙은 회색(primary/secondary = grey.shade800)이 그대로 쓰이면
                // 선택된 칸이 너무 어두워 글자가 잘 안 보이므로 옅은 회색으로 지정
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? Colors.grey.shade300
                        : Colors.white,
                  ),
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? Colors.grey.shade900
                        : Colors.grey.shade600,
                  ),
                  side: WidgetStatePropertyAll(
                    BorderSide(color: Colors.grey.shade300),
                  ),
                ),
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
                        child: bars.isEmpty
                            ? const Center(child: Text('이 기간에는 기록이 없습니다'))
                            : LineChart(_chartData(bars, barSeries, maxX)),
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
            radius: _range.dotRadius,
            color: s.color.withValues(alpha: 0.35),
            strokeWidth: 0,
          ),
        ),
      );

  LineChartData _chartData(
    List<LineChartBarData> bars,
    List<_Series> barSeries,
    double maxX,
  ) {
    // 아래쪽 날짜 라벨 간격: 2주 = 2일마다, 3개월 = 15일마다 (오늘 기준)
    final labelEvery = _range.labelEvery;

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
          getTooltipItems: (spots) => spots.map((spot) {
            final s = barSeries[spot.barIndex];
            // 그날 기록이 정수면 단계 이름(예: 기분 기록 높음),
            // 7일 평균이나 같은 날 여러 기록의 평균은 숫자(예: 에너지 7일 평균 3.4)
            final isStep = !s.isTrend && spot.y == spot.y.roundToDouble();
            return LineTooltipItem(
              isStep
                  ? '${s.name} ${EnergyScale.stepLabels[spot.y.round() - 1]}'
                  : '${s.name} ${spot.y.toStringAsFixed(1)}',
              TextStyle(color: s.color, fontWeight: FontWeight.bold),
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
              // 오늘(마지막 칸)은 항상 표시, 나머지는 간격에 맞을 때만
              final isLast = x == maxX.round();
              final fromEnd = maxX.round() - x;
              if (!isLast && fromEnd % labelEvery != 0) {
                return const SizedBox.shrink();
              }
              final date = _rangeStart.add(Duration(days: x));
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  isLast ? '오늘' : '${date.month}/${date.day}',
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
