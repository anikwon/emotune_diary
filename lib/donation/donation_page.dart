// lib/donation/donation_page.dart
import 'package:flutter/material.dart';

import 'donation_store.dart';

/// 후원 금액 한 칸의 정보
class DonationTier {
  const DonationTier({
    required this.productId,
    required this.price,
    required this.title,
    required this.caption,
  });

  final String productId; // 스토어 콘솔에 똑같은 이름으로 등록할 상품 ID
  final int price; // 표시용 금액 (원)
  final String title;
  final String caption;
}

const donationTiers = <DonationTier>[
  DonationTier(
    productId: 'support_1000',
    price: 1000,
    title: '작은 응원',
    caption: '가볍게 고마움을 전하고 싶을 때',
  ),
  DonationTier(
    productId: 'support_2000',
    price: 2000,
    title: '든든한 응원',
    caption: '이 앱이 계속 자라기를 바랄 때',
  ),
  DonationTier(
    productId: 'support_3000',
    price: 3000,
    title: '큰 응원',
    caption: '개발을 크게 밀어 주고 싶을 때',
  ),
];

// 화면 문구는 여기서만 관리합니다. 수정은 이 부분만 하면 됩니다.
const donationIntro = '''
EmoTune Diary는 무료로 드리는 앱입니다.

다만 AI가 일기의 기분을 읽어 주는 기능은 분석할 때마다 작은 비용이 듭니다. 사용하시는 분이 늘어날수록 이 비용을 개발자 혼자 감당하기 어려워져요.

앱이 도움이 되셨다면, 마음이 내킬 때 커피 한 잔 값으로 응원해 주세요. 보내주신 후원은 AI 분석 비용과 버그 수정, 새 기능 개발에 쓰겠습니다.

후원 여부와 상관없이 모든 기능은 똑같이 쓰실 수 있어요. 부담 없이 천천히 생각해 주셔도 충분합니다.
''';

class DonationPage extends StatefulWidget {
  const DonationPage({super.key});

  @override
  State<DonationPage> createState() => _DonationPageState();
}

class _DonationPageState extends State<DonationPage> {
  final DonationStore _store = DonationStore.instance;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStoreChanged);
    _store.onMessage = _showSnack;
    // 결제 가능 여부와 구매 기록(이미 후원한 금액)을 다시 불러옴
    _store.refresh();
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    if (_store.onMessage == _showSnack) _store.onMessage = null;
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _onTapTier(DonationTier tier) async {
    // 금액별 1회 한정, 결제 진행 중에는 다시 누르지 않게
    if (_store.owned.contains(tier.productId) ||
        _store.pending.contains(tier.productId)) {
      return;
    }
    final error = await _store.buy(tier.productId);
    if (error != null) _showSnack(error);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // 1000 -> 1,000원 형식으로 바꿉니다.
  String _won(int price) {
    final digits = price.toString().replaceAllMapped(
          RegExp(r'\B(?=(\d{3})+(?!\d))'),
          (m) => ',',
        );
    return '$digits원';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('개발자 후원'),
        actions: [
          TextButton(
            onPressed: _store.restore,
            child: const Text('구매 복원'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('이 앱을 응원해 주세요', style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          Text(donationIntro, style: const TextStyle(height: 1.7)),
          const SizedBox(height: 20),
          for (final tier in donationTiers)
            Card(
              child: ListTile(
                // 스토어에서 받은 현지 가격을 우선 쓰고, 못 받았을 때만 기본 금액을 씁니다.
                title: Text(
                  '${_store.products[tier.productId]?.price ?? _won(tier.price)} · ${tier.title}',
                ),
                subtitle: Text(tier.caption),
                trailing: _store.owned.contains(tier.productId)
                    ? const Icon(Icons.check_circle, color: Colors.green)
                    : OutlinedButton(
                        onPressed: () => _onTapTier(tier),
                        child: const Text('후원하기'),
                      ),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            '금액마다 한 번씩 후원할 수 있어요. 후원은 선택 사항이며, 일기 기록과 분석 기능에는 아무 영향이 없습니다.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
