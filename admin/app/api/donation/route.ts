import { isFromApp } from "@/lib/auth";
import { DONATION_PRICES, isValidInstallId } from "@/lib/rules";
import { keys, store } from "@/lib/store";

/**
 * 앱이 후원 완료를 알림: { productId, installId }
 *
 * 지금 앱은 테스트 모드라 모두 test=true 로 기록합니다. 실제 결제를 붙인 뒤에는
 * Google Play 영수증 검증을 거친 것만 test=false 로 기록해야 합니다.
 */
export async function POST(request: Request) {
  if (!isFromApp(request)) return Response.json({ error: "앱 인증에 실패했습니다." }, { status: 401 });

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "요청 형식이 올바르지 않습니다." }, { status: 400 });
  }
  const { productId, installId } = (body ?? {}) as Record<string, unknown>;
  if (!isValidInstallId(installId) || typeof productId !== "string" || !(productId in DONATION_PRICES)) {
    return Response.json({ error: "요청 형식이 올바르지 않습니다." }, { status: 400 });
  }

  // 영수증 검증이 아직 없으므로, 앱이 뭐라고 보내든 지금은 모두 테스트로 기록
  const isTest = true;
  await store.pushRecent(keys.donations, {
    at: new Date().toISOString(),
    productId,
    price: DONATION_PRICES[productId],
    test: isTest,
  });
  return Response.json({ ok: true });
}
