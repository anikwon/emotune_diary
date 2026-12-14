import { hashInstallId, isFromApp } from "@/lib/auth";
import { MAX_FEEDBACK_CHARS, isValidInstallId, kstDay } from "@/lib/rules";
import { keys, store } from "@/lib/store";

/** 앱이 보내는 피드백: { message, installId, appVersion } */
export async function POST(request: Request) {
  if (!isFromApp(request)) return Response.json({ error: "앱 인증에 실패했습니다." }, { status: 401 });

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "요청 형식이 올바르지 않습니다." }, { status: 400 });
  }
  const { message, installId, appVersion } = (body ?? {}) as Record<string, unknown>;
  if (!isValidInstallId(installId) || typeof message !== "string" || !message.trim()) {
    return Response.json({ error: "보낼 내용을 입력해 주세요." }, { status: 400 });
  }
  if (message.length > MAX_FEEDBACK_CHARS) {
    return Response.json({ error: `${MAX_FEEDBACK_CHARS}자 이내로 적어 주세요.` }, { status: 413 });
  }

  // 같은 기기에서 하루 5건까지 (도배 방지)
  const day = kstDay(new Date());
  const count = await store.incr(`rate:${day}:feedback:${hashInstallId(installId)}`, 1, 2 * 24 * 60 * 60);
  if (count > 5) {
    return Response.json({ error: "오늘은 더 보낼 수 없습니다. 내일 다시 보내 주세요." }, { status: 429 });
  }

  // 설치 ID는 저장하지 않음. 같은 사람의 글인지만 알 수 있도록 짧은 해시만 남김
  await store.pushRecent(keys.feedback, {
    at: new Date().toISOString(),
    message: message.trim(),
    appVersion: typeof appVersion === "string" ? appVersion.slice(0, 20) : null,
    from: hashInstallId(installId).slice(0, 6),
  });
  return Response.json({ ok: true });
}
