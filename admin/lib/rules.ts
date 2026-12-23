// 네트워크·저장소와 무관한 순수 함수 모음 (lib/rules.test.ts 에서 단위 테스트)

/** 일기 본문 최대 길이(글자). 이보다 길면 비용 폭주를 막기 위해 거절 */
export const MAX_DIARY_CHARS = 5_000;

/** 피드백 최대 길이(글자) */
export const MAX_FEEDBACK_CHARS = 2_000;

/**
 * 후원 상품 ID → 금액(원). 앱의 donationTiers 와 같아야 함.
 * tip_* 는 소모성 상품(현재 버전). support_* 는 예전 비소모성 상품으로, 이미 기록된 후원을 위해 남겨 둠.
 */
export const DONATION_PRICES: Record<string, number> = {
  tip_1000: 1000,
  tip_2000: 2000,
  tip_3000: 3000,
  support_1000: 1000,
  support_2000: 2000,
  support_3000: 3000,
};

/**
 * Claude Haiku 5.5 가격 (달러 / 100만 토큰, 프롬프트 10만 토큰 이하 기준).
 * 관리자 페이지의 '추정 비용' 계산용. 실제 청구액은 Anthropic 콘솔 기준.
 */
export const PRICE_PER_MTOK = { input: 0.1, output: 0.5 };

/** 한국 시간 기준 날짜 문자열 (YYYY-MM-DD) */
export function kstDay(date: Date): string {
  const kst = new Date(date.getTime() + 9 * 60 * 60 * 1000);
  return kst.toISOString().slice(0, 10);
}

/** [end] 를 포함해 거꾸로 [count]일의 한국 날짜 목록 (오래된 날 먼저) */
export function recentKstDays(end: Date, count: number): string[] {
  const days: string[] = [];
  for (let i = count - 1; i >= 0; i--) {
    days.push(kstDay(new Date(end.getTime() - i * 24 * 60 * 60 * 1000)));
  }
  return days;
}

/** [start]부터 [end]까지(둘 다 포함) 한국 날짜 목록. YYYY-MM-DD 형식 */
export function kstDaysBetween(start: string, end: string): string[] {
  const days: string[] = [];
  const cursor = new Date(`${start}T00:00:00Z`);
  const last = new Date(`${end}T00:00:00Z`);
  while (cursor <= last) {
    days.push(cursor.toISOString().slice(0, 10));
    cursor.setUTCDate(cursor.getUTCDate() + 1);
  }
  return days;
}

/** 날짜별 통계 보관 기간과 같음 (lib/store.ts 의 DAY_TTL) */
export const MAX_CREDIT_DAYS = 400;

export type CreditStart = { startUsd: number; since: string };

/**
 * 추정 잔액의 출발점: 콘솔에서 본 잔액(CREDIT_BALANCE_USD)과 그 날짜(CREDIT_BALANCE_AT, 한국 날짜).
 * 값이 없거나 형식이 틀리거나, 날짜가 미래이거나 너무 오래되었으면 null
 */
export function parseCreditStart(
  balance: string | undefined,
  at: string | undefined,
  today: string,
): CreditStart | null {
  const startUsd = Number(balance?.trim());
  const since = at?.trim() ?? "";
  if (!balance?.trim() || !Number.isFinite(startUsd) || startUsd < 0) return null;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(since) || Number.isNaN(Date.parse(`${since}T00:00:00Z`))) return null;
  if (since > today) return null;
  if (kstDaysBetween(since, today).length > MAX_CREDIT_DAYS) return null;
  return { startUsd, since };
}

/** 토큰 수 → 추정 비용(달러) */
export function estimateCostUsd(inputTokens: number, outputTokens: number): number {
  return (
    (inputTokens * PRICE_PER_MTOK.input + outputTokens * PRICE_PER_MTOK.output) /
    1_000_000
  );
}

/** 환경 변수 정수 (없거나 이상하면 기본값) */
export function intEnv(value: string | undefined, fallback: number): number {
  const n = Number(value);
  return Number.isFinite(n) && n > 0 ? Math.floor(n) : fallback;
}

/** 설치 ID 형식 검사: 앱이 만든 무작위 영숫자·하이픈 (8~64자) */
export function isValidInstallId(value: unknown): value is string {
  return typeof value === "string" && /^[A-Za-z0-9-]{8,64}$/.test(value);
}

export type MoodScores = { energy: number; mood: number };

/** 모델이 돌려준 JSON 문자열에서 1~10 정수 점수 두 개를 꺼냄. 형식이 틀리면 null */
export function parseScores(text: string): MoodScores | null {
  let json: unknown;
  try {
    json = JSON.parse(text);
  } catch {
    return null;
  }
  if (typeof json !== "object" || json === null) return null;
  const { energy, mood } = json as Record<string, unknown>;
  const ok = (v: unknown) => Number.isInteger(v) && (v as number) >= 1 && (v as number) <= 10;
  return ok(energy) && ok(mood) ? { energy: energy as number, mood: mood as number } : null;
}
