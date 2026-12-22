// lib/donation/donation_store.dart
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../emotune_server.dart';

/// 구글 플레이 결제로 받는 후원 처리.
///
/// - 후원 상품은 금액마다 한 번만 살 수 있는 "1회성 상품"입니다 (buyNonConsumable).
///   그래서 앱을 다시 설치해도 플레이의 구매 기록으로 '후원 완료' 표시가 돌아옵니다.
/// - 결제 결과는 앱 전체에서 이 객체 하나가 받습니다. 후원 화면을 닫은 뒤에 결제가
///   끝나도 구매 확정(completePurchase)을 빠뜨리지 않기 위해서입니다.
///   (확정하지 않은 구매는 플레이가 3일 뒤 자동으로 환불합니다)
/// - 상품 ID는 플레이 콘솔의 인앱 상품 ID와 똑같아야 합니다 (donation_page.dart의 donationTiers).
class DonationStore extends ChangeNotifier {
  DonationStore._();

  static final DonationStore instance = DonationStore._();

  StreamSubscription<List<PurchaseDetails>>? _subscription;
  Set<String> _productIds = const {};

  /// 플레이 결제를 쓸 수 있는지. null이면 아직 확인 전
  bool? available;

  /// 플레이에서 불러온 상품 (ID → 상품 정보). 콘솔에 등록되지 않은 상품은 빠짐
  final Map<String, ProductDetails> products = {};

  /// 이미 후원한 상품 ID (플레이 구매 기록 기준)
  final Set<String> owned = {};

  /// 결제가 진행 중인 상품 ID
  final Set<String> pending = {};

  /// 후원 화면이 열려 있을 때 안내 문구를 띄우는 곳. 화면이 닫히면 null
  void Function(String message)? onMessage;

  /// 앱 시작 때 한 번 부릅니다. 결제 결과를 듣기 시작하고, 확정되지 않은 예전 구매를 마저 확정합니다.
  Future<void> start(Set<String> productIds) async {
    _productIds = productIds;
    if (_subscription != null) return;
    try {
      _subscription = InAppPurchase.instance.purchaseStream.listen(
        _onPurchases,
        onError: (Object e) => debugPrint('Purchase stream error: $e'),
      );
      await refresh();
    } catch (e) {
      // 결제를 지원하지 않는 기기·환경(에뮬레이터, 테스트 등): 후원만 못 할 뿐 앱은 그대로 동작
      debugPrint('Donation store start error: $e');
      available = false;
      notifyListeners();
    }
  }

  /// 결제 가능 여부, 상품 정보, 구매 기록을 다시 불러옵니다. 후원 화면을 열 때마다 부릅니다.
  Future<void> refresh() async {
    try {
      available = await InAppPurchase.instance.isAvailable();
      if (available == true) {
        final response =
            await InAppPurchase.instance.queryProductDetails(_productIds);
        if (response.error != null) {
          debugPrint('Product query error: ${response.error}');
        }
        if (response.notFoundIDs.isNotEmpty) {
          debugPrint(
              'Products not found in Play Console: ${response.notFoundIDs}');
        }
        products
          ..clear()
          ..addEntries(response.productDetails.map((p) => MapEntry(p.id, p)));
        // 이미 산 상품은 purchaseStream으로 'restored' 상태가 되어 돌아옴
        await InAppPurchase.instance.restorePurchases();
      }
    } catch (e) {
      debugPrint('Donation refresh error: $e');
      available = false;
    }
    notifyListeners();
  }

  /// 후원 결제를 시작합니다. 시작하지 못하면 사용자에게 보여줄 문구를, 시작했으면 null을 돌려줍니다.
  /// 결제 결과는 나중에 purchaseStream으로 따로 들어옵니다.
  Future<String?> buy(String productId) async {
    final product = products[productId];
    if (available != true || product == null) {
      return '지금은 후원을 진행할 수 없어요. 구글 플레이 연결을 확인한 뒤 잠시 후 다시 시도해 주세요.';
    }
    try {
      final started = await InAppPurchase.instance.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      );
      if (!started) return '결제 창을 열지 못했어요. 잠시 후 다시 시도해 주세요.';
      pending.add(productId);
      notifyListeners();
      return null;
    } catch (e) {
      debugPrint('Buy error: $e');
      return '결제 창을 열지 못했어요. 잠시 후 다시 시도해 주세요.';
    }
  }

  /// 구매 복원. 앱 내 구입 항목은 심사 요건상 복원 수단이 있어야 하므로 버튼으로 호출합니다.
  /// 복원된 구매는 purchaseStream의 restored 상태로 들어와 owned에 반영됩니다.
  Future<void> restore() async {
    try {
      await InAppPurchase.instance.restorePurchases();
      onMessage?.call('구매 기록을 확인했어요. 이전에 후원하신 내역이 있으면 표시됩니다.');
    } catch (e) {
      debugPrint('Restore error: $e');
      onMessage?.call('구매 복원을 하지 못했어요. 잠시 후 다시 시도해 주세요.');
    }
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      final id = purchase.productID;
      switch (purchase.status) {
        case PurchaseStatus.pending:
          pending.add(id);
          onMessage?.call('결제를 처리하는 중이에요. 완료되면 후원 완료로 표시됩니다.');
        case PurchaseStatus.purchased:
          pending.remove(id);
          owned.add(id);
          // 관리자 페이지 집계용. 실패해도 무시 (실제 매출은 플레이 콘솔 기준)
          unawaited(EmotuneServer().reportDonation(id));
          onMessage?.call('후원해 주셔서 고마워요. 덕분에 앱을 계속 가꿔 갈 수 있어요.');
        case PurchaseStatus.restored:
          pending.remove(id);
          owned.add(id);
        case PurchaseStatus.error:
          pending.remove(id);
          onMessage?.call('결제를 완료하지 못했어요. 다시 시도해 주세요.');
          debugPrint('Purchase error: ${purchase.error}');
        case PurchaseStatus.canceled:
          pending.remove(id);
      }
      // 구매 확정. 빠뜨리면 플레이가 3일 뒤 환불하고, 같은 결과가 계속 다시 들어옴
      if (purchase.pendingCompletePurchase) {
        try {
          await InAppPurchase.instance.completePurchase(purchase);
        } catch (e) {
          // 다음 앱 시작 때 restorePurchases로 다시 들어오므로 그때 재시도됨
          debugPrint('Complete purchase error: $e');
        }
      }
    }
    notifyListeners();
  }
}
