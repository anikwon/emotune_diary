import { createSign } from "crypto";

/**
 * 구글 플레이 영수증 검증 (Google Play Developer API).
 *
 * 필요한 환경 변수: GOOGLE_PLAY_SERVICE_ACCOUNT_JSON
 *  - 플레이 콘솔에서 만든 서비스 계정의 JSON 키 전체 내용
 *  - 이 서비스 계정에 "재무 데이터 보기" 권한이 있어야 합니다
 * 이 값이 없으면 검증을 할 수 없으므로, 호출하는 쪽이 테스트로 기록하도록 합니다.
 *
 * 외부 라이브러리 없이 Node 내장 crypto로 서비스 계정 JWT를 만들어 토큰을 받습니다.
 */

export const PLAY_PACKAGE_NAME = "io.github.anikwon.emotune.diary";

const TOKEN_URL = "https://oauth2.googleapis.com/token";
const SCOPE = "https://www.googleapis.com/auth/androidpublisher";

type ServiceAccount = { client_email: string; private_key: string };

let cachedToken: { value: string; expiresAt: number } | null = null;

export function playVerificationConfigured(): boolean {
  return !!process.env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON;
}

function loadServiceAccount(): ServiceAccount {
  const raw = process.env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON;
  if (!raw) throw new Error("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON 이 없습니다.");
  const parsed = JSON.parse(raw) as Partial<ServiceAccount>;
  if (!parsed.client_email || !parsed.private_key) {
    throw new Error("서비스 계정 JSON 형식이 올바르지 않습니다.");
  }
  return { client_email: parsed.client_email, private_key: parsed.private_key };
}

function base64url(input: Buffer | string): string {
  return Buffer.from(input).toString("base64url");
}

async function getAccessToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.expiresAt - 60 > now) return cachedToken.value;

  const sa = loadServiceAccount();
  const header = base64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = base64url(
    JSON.stringify({
      iss: sa.client_email,
      scope: SCOPE,
      aud: TOKEN_URL,
      iat: now,
      exp: now + 3600,
    }),
  );
  const unsigned = `${header}.${claims}`;
  const signature = createSign("RSA-SHA256").update(unsigned).sign(sa.private_key).toString("base64url");

  const res = await fetch(TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${signature}`,
    }),
  });
  if (!res.ok) throw new Error(`Google 토큰 요청 실패: ${res.status}`);
  const json = (await res.json()) as { access_token: string; expires_in: number };
  cachedToken = { value: json.access_token, expiresAt: now + json.expires_in };
  return json.access_token;
}

/**
 * 앱이 보낸 purchaseToken이 실제로 결제 완료된 후원인지 확인합니다.
 * purchaseState 0 = 결제 완료. 환불·취소된 구매는 통과시키지 않습니다.
 */
export async function verifyDonationPurchase(productId: string, purchaseToken: string): Promise<boolean> {
  const token = await getAccessToken();
  const url =
    `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/${PLAY_PACKAGE_NAME}` +
    `/purchases/products/${encodeURIComponent(productId)}/tokens/${encodeURIComponent(purchaseToken)}`;
  const res = await fetch(url, { headers: { Authorization: `Bearer ${token}` } });
  if (!res.ok) return false;
  const json = (await res.json()) as { purchaseState?: number };
  return json.purchaseState === 0;
}
