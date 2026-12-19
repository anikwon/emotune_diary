import { isFromApp } from "@/lib/auth";
import { playVerificationConfigured, verifyDonationPurchase } from "@/lib/googlePlay";
import { DONATION_PRICES, isValidInstallId } from "@/lib/rules";
import { keys, store } from "@/lib/store";

/**
 * 앱이 후원 완료를 알림: { productId, installId, purchaseToken? }
 *
 * - 서비스 계정(GOOGLE_PLAY_SERVICE_ACCOUNT_JSON)이 설정되어 있고 purchaseToken이 오면
 *   구글 플레이에서 결제 완료를 확인한 뒤에만 test=false(실제)로 기록합니다.
 * - 설정이 없거나 토큰이 없으면 확인할 수 없으므로 test=true(테스트)로 기록합니다.
 * - 설정은 있는데 검증이 실패하면 기록하지 않습니다 (실제 매출을 허위로 쌓지 않기 위해).
 */
export async function POST(request: Request) {
  if (!isFromApp(request)) return Response.json({ error: "앱 인증에 실패했습니다." }, { status: 401 });

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "요청 형식이 올바르지 않습니다." }, { status: 400 });
  }
  const { productId, installId, purchaseToken } = (body ?? {}) as Record<string, unknown>;
  if (!isValidInstallId(installId) || typeof productId !== "string" || !(productId in DONATION_PRICES)) {
    return Response.json({ error: "요청 형식이 올바르지 않습니다." }, { status: 400 });
  }

  let isTest = true;
  if (playVerificationConfigured() && typeof purchaseToken === "string" && purchaseToken.length > 0) {
    try {
      const verified = await verifyDonationPurchase(productId, purchaseToken);
      if (!verified) {
        return Response.json({ error: "결제 영수증을 확인하지 못했습니다." }, { status: 402 });
      }
      isTest = false;
    } catch {
      return Response.json({ error: "결제 영수증 확인 중 오류가 났습니다." }, { status: 502 });
    }
  }

  await store.pushRecent(keys.donations, {
    at: new Date().toISOString(),
    productId,
    price: DONATION_PRICES[productId],
    test: isTest,
  });
  return Response.json({ ok: true });
}
