import Anthropic from "@anthropic-ai/sdk";
import { hashInstallId, isFromApp } from "@/lib/auth";
import { analyzeDiary } from "@/lib/mood";
import { MAX_DIARY_CHARS, intEnv, isValidInstallId, kstDay } from "@/lib/rules";
import { keys, store } from "@/lib/store";

// 앱이 보내는 요청: { text, installId, appVersion }
// 응답: 성공 { energy, mood } / 실패 { error: 화면에 보여 줄 한국어 문구 }
//
// 개인정보: 일기 본문(text)은 분석에만 쓰고 저장·기록(console.log 포함)하지 않습니다.

function fail(status: number, error: string) {
  return Response.json({ error }, { status });
}

export async function POST(request: Request) {
  if (!isFromApp(request)) return fail(401, "앱 인증에 실패했습니다. 앱을 최신 버전으로 업데이트해 주세요.");

  if (process.env.MOOD_ENABLED === "false") {
    return fail(503, "AI 기분 분석이 잠시 쉬는 중입니다. 에너지는 직접 기록해 주세요.");
  }
  if (!process.env.ANTHROPIC_API_KEY) {
    return fail(503, "AI 분석 서버가 아직 준비되지 않았습니다.");
  }

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return fail(400, "요청 형식이 올바르지 않습니다.");
  }
  const { text, installId } = (body ?? {}) as Record<string, unknown>;
  if (!isValidInstallId(installId)) return fail(400, "요청 형식이 올바르지 않습니다.");
  if (typeof text !== "string" || text.trim().length === 0) {
    return fail(400, "분석할 일기 내용이 없습니다.");
  }
  if (text.length > MAX_DIARY_CHARS) {
    return fail(413, `일기가 너무 길어 분석할 수 없습니다 (최대 ${MAX_DIARY_CHARS.toLocaleString()}자).`);
  }

  const day = kstDay(new Date());

  // 한도: 기기별 하루 N회, 전체 하루 M회 (키 요금 폭주 방지)
  const perInstall = await store.incr(keys.installCount(day, hashInstallId(installId)), 1, 2 * 24 * 60 * 60);
  if (perInstall > intEnv(process.env.DAILY_LIMIT_PER_INSTALL, 30)) {
    await store.incr(keys.day(day, "limited"));
    return fail(429, "오늘 AI 분석 횟수를 모두 사용했습니다. 내일 다시 시도해 주세요.");
  }
  const total = await store.incr(keys.day(day, "requests"));
  if (total > intEnv(process.env.DAILY_LIMIT_TOTAL, 2000)) {
    await store.incr(keys.day(day, "limited"));
    return fail(429, "오늘은 AI 분석 요청이 많아 잠시 멈췄습니다. 내일 다시 시도해 주세요.");
  }
  await store.addToCount(keys.installs(day), hashInstallId(installId));

  try {
    const outcome = await analyzeDiary(text.trim());
    await store.incr(keys.day(day, "in_tokens"), outcome.inputTokens);
    await store.incr(keys.day(day, "out_tokens"), outcome.outputTokens);

    if (outcome.ok) return Response.json(outcome.scores);

    await store.incr(keys.day(day, "errors"));
    switch (outcome.reason) {
      case "refusal":
        return fail(422, "AI가 이 일기의 분석을 거절했습니다. 직접 기록해 주세요.");
      case "truncated":
        return fail(502, "AI 응답이 중간에 끊겼습니다. 다시 시도해 주세요.");
      default:
        return fail(502, "AI 응답 형식이 올바르지 않습니다.");
    }
  } catch (error) {
    await store.incr(keys.day(day, "errors"));
    // 오류 종류만 기록 (요청 본문은 남기지 않음)
    if (error instanceof Anthropic.RateLimitError) {
      return fail(429, "AI 요청이 많습니다. 잠시 후 다시 시도해 주세요.");
    }
    if (error instanceof Anthropic.AuthenticationError || error instanceof Anthropic.PermissionDeniedError) {
      console.error("mood: Anthropic key rejected", error.status);
      return fail(503, "AI 분석 서버 설정에 문제가 있습니다. 개발자에게 알려 주세요.");
    }
    if (error instanceof Anthropic.APIError) {
      console.error("mood: Anthropic API error", error.status);
      return fail(503, "AI 분석을 지금 할 수 없습니다. 잠시 후 다시 시도해 주세요.");
    }
    console.error("mood: unexpected error", error instanceof Error ? error.name : "unknown");
    return fail(500, "AI 분석 중 오류가 났습니다. 잠시 후 다시 시도해 주세요.");
  }
}
