import { createHash, timingSafeEqual } from "node:crypto";

/** 두 문자열을 길이·내용 정보가 새지 않게 비교 */
function safeEqual(a: string, b: string): boolean {
  const ha = createHash("sha256").update(a).digest();
  const hb = createHash("sha256").update(b).digest();
  return timingSafeEqual(ha, hb);
}

/**
 * 앱에서 온 요청인지 확인. APP_SHARED_SECRET 이 설정되어 있을 때만 검사합니다.
 * (APK에서 값을 꺼낼 수 있으므로 완벽한 보호는 아니고, 한도와 함께 쓰는 1차 장치)
 */
export function isFromApp(request: Request): boolean {
  const secret = process.env.APP_SHARED_SECRET;
  if (!secret) return true;
  return safeEqual(request.headers.get("x-emotune-app") ?? "", secret);
}

/** 관리자 요청인지 확인. ADMIN_PASSWORD 가 없으면 항상 거절 */
export function isAdmin(request: Request): boolean {
  const password = process.env.ADMIN_PASSWORD;
  if (!password) return false;
  const header = request.headers.get("authorization") ?? "";
  const given = header.startsWith("Bearer ") ? header.slice(7) : "";
  return given.length > 0 && safeEqual(given, password);
}

/** 설치 ID를 그대로 저장하지 않도록 해시 (한도 계산용) */
export function hashInstallId(installId: string): string {
  return createHash("sha256").update(`emotune:${installId}`).digest("hex").slice(0, 32);
}
