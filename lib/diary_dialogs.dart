import 'package:flutter/material.dart';

import 'energy_icon.dart';
import 'mood_analyzer.dart';

/// 일기 추가 시 선택 결과
class EnergyPick {
  const EnergyPick.manual(String this.level) : useAi = false;
  const EnergyPick.ai()
      : useAi = true,
        level = null;

  /// true면 'AI 자동 기록' (에너지·기분 모두 AI가 판단)
  final bool useAi;

  /// 직접 기록일 때 고른 5단계 에너지
  final String? level;
}

/// 일기 추가 첫 단계: 5단계 에너지 선택 (또는 AI 자동 기록 선택).
///
/// `Navigator.pop`으로 [EnergyPick]을 돌려주고, 취소하면 null입니다.
///
/// 화면 회전(가로)처럼 세로 공간이 좁아도 넘치지 않도록
/// `scrollable: true`로 내용 전체를 스크롤할 수 있게 했습니다.
class EnergyPickerDialog extends StatefulWidget {
  const EnergyPickerDialog({super.key, this.initialLevel = '보통'});

  final String initialLevel;

  @override
  State<EnergyPickerDialog> createState() => _EnergyPickerDialogState();
}

class _EnergyPickerDialogState extends State<EnergyPickerDialog> {
  late String _level = widget.initialLevel;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('오늘의 에너지'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final level in MoodAnalyzer.energyLevels)
            RadioListTile<String>(
              title: Text(level),
              secondary: EnergyIcon(level),
              value: level,
              groupValue: _level,
              onChanged: (value) => setState(() => _level = value!),
            ),
        ],
      ),
      actions: [
        // AI 자동 기록: 에너지를 고르지 않고 일기 본문만 쓰면 AI가 점수를 매김
        TextButton.icon(
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('AI 자동 기록'),
          onPressed: () => Navigator.pop(context, const EnergyPick.ai()),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        // 직접 기록 (기본 흐름): 5단계 에너지 선택 → 일기 작성
        TextButton(
          onPressed: () => Navigator.pop(context, EnergyPick.manual(_level)),
          child: const Text('다음'),
        ),
      ],
    );
  }
}

/// 일기 수정 창.
///
/// 저장하면 `Navigator.pop`으로 고른 5단계 에너지 이름을 돌려주고, 취소하면 null입니다.
/// 본문은 [controller]에 그대로 반영됩니다.
///
/// 레이아웃 깨짐 방지
/// - 키보드가 올라오면 창 높이가 줄어들기 때문에, 높이를 꽉 채우는 Expanded 대신
///   줄 수가 정해진 입력칸 + 전체 스크롤로 구성했습니다.
/// - 가로 화면에서는 입력칸 줄 수를 줄이고 바깥 여백도 줄입니다.
class EditDiaryDialog extends StatefulWidget {
  const EditDiaryDialog({
    super.key,
    required this.controller,
    required this.initialEmotion,
    this.aiInfo,
  });

  final TextEditingController controller;
  final String initialEmotion;

  /// AI 기록일 때 보여줄 안내 문구 (없으면 표시하지 않음)
  final String? aiInfo;

  @override
  State<EditDiaryDialog> createState() => _EditDiaryDialogState();
}

class _EditDiaryDialogState extends State<EditDiaryDialog> {
  late String _emotion = widget.initialEmotion;

  @override
  Widget build(BuildContext context) {
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    return Dialog(
      insetPadding: isLandscape
          ? const EdgeInsets.symmetric(horizontal: 24, vertical: 8)
          : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        // 가로 화면·태블릿에서 너무 넓어지지 않게
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '일기 수정',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (widget.aiInfo != null) ...[
                Text(
                  widget.aiInfo!,
                  style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
                ),
                const SizedBox(height: 8),
              ],
              // 에너지 수준 선택 (수정 가능)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final level in MoodAnalyzer.energyLevels)
                    ChoiceChip(
                      avatar: EnergyIcon(level, size: 18),
                      label: Text(level),
                      selected: _emotion == level,
                      selectedColor: Colors.grey.shade400,
                      onSelected: (_) => setState(() => _emotion = level),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: TextField(
                  controller: widget.controller,
                  // 내용이 길면 입력칸 안에서 스크롤
                  minLines: isLandscape ? 3 : 8,
                  maxLines: isLandscape ? 5 : 14,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: '일기를 수정해주세요...',
                    hintStyle: TextStyle(color: Colors.grey.shade600, fontSize: 18),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('취소'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context, _emotion),
                    child: const Text('저장'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
