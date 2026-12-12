import 'package:flutter/material.dart';

/// 메인 화면 배치: 달력 + (경고) + 일기 목록.
///
/// 레이아웃 깨짐 방지
/// - 세로 화면: 위에 달력, 아래에 일기 목록 (기존 배치).
///   달력+경고가 화면보다 크면(작은 화면·큰 글꼴) 위쪽 영역만 스크롤됩니다.
/// - 가로 화면: 세로 공간이 달력 높이보다 작아 넘치므로,
///   왼쪽에 달력(스크롤 가능), 오른쪽에 일기 목록을 나란히 둡니다.
class HomeLayout extends StatelessWidget {
  const HomeLayout({
    super.key,
    required this.calendar,
    required this.list,
    this.warning,
  });

  final Widget calendar;
  final Widget list;

  /// 에너지 변동 경고 (없으면 null)
  final Widget? warning;

  /// 세로 화면에서 일기 목록에 최소한 남겨둘 높이
  static const double minListHeight = 200;

  @override
  Widget build(BuildContext context) {
    final top = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        calendar,
        const SizedBox(height: 10),
        if (warning != null) warning!,
      ],
    );

    if (MediaQuery.orientationOf(context) == Orientation.landscape) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: SingleChildScrollView(child: top)),
          Expanded(child: list),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          // 위쪽(달력+경고)은 목록 최소 높이를 뺀 만큼까지만 차지하고, 넘치면 스크롤
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (constraints.maxHeight - minListHeight)
                  .clamp(0, double.infinity),
            ),
            child: SingleChildScrollView(child: top),
          ),
          Expanded(child: list),
        ],
      ),
    );
  }
}
