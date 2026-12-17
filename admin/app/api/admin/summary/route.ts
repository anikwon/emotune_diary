import { isAdmin } from "@/lib/auth";
import { fetchMonthCost } from "@/lib/anthropic-cost";
import { estimateCostUsd, intEnv, kstDay, kstDaysBetween, parseCreditStart, recentKstDays } from "@/lib/rules";
import { isPersistentStore, keys, store } from "@/lib/store";

export const dynamic = "force-dynamic";

type Feedback = { at: string; message: string; appVersion: string | null; from: string };
type Donation = { at: string; productId: string; price: number; test: boolean };

/** 관리자 페이지에 보여 줄 요약. Authorization: Bearer <ADMIN_PASSWORD> 필요 */
export async function GET(request: Request) {
  if (!process.env.ADMIN_PASSWORD) {
    return Response.json({ error: "ADMIN_PASSWORD 환경 변수를 먼저 설정해 주세요." }, { status: 503 });
  }
  if (!isAdmin(request)) {
    return Response.json({ error: "비밀번호가 올바르지 않습니다." }, { status: 401 });
  }

  const now = new Date();
  const days = recentKstDays(now, 30);

  const names = ["requests", "errors", "limited", "in_tokens", "out_tokens"] as const;
  const values = await store.getNumbers(days.flatMap((d) => names.map((n) => keys.day(d, n))));
  const installs = await Promise.all(days.map((d) => store.countMembers(keys.installs(d))));

  const daily = days.map((date, i) => {
    const [requests, errors, limited, inTokens, outTokens] = values.slice(i * names.length, (i + 1) * names.length);
    return {
      date,
      requests,
      errors,
      limited,
      installs: installs[i],
      inTokens,
      outTokens,
      estUsd: estimateCostUsd(inTokens, outTokens),
    };
  });

  // 이번 달(한국 날짜 기준) 추정 비용
  const month = kstDay(now).slice(0, 7);
  const monthEstUsd = daily.filter((d) => d.date.startsWith(month)).reduce((s, d) => s + d.estUsd, 0);

  // 추정 잔액: 콘솔에서 본 잔액에서 그날부터 이 서버가 쓴 추정 비용을 뺌
  // (잔액을 본 날의 사용분도 빼므로 실제보다 조금 적게 보일 수 있음)
  const start = parseCreditStart(process.env.CREDIT_BALANCE_USD, process.env.CREDIT_BALANCE_AT, kstDay(now));
  let credit: { available: false } | { available: true; startUsd: number; since: string; spentUsd: number; remainingUsd: number } = {
    available: false,
  };
  if (start) {
    const sinceDays = kstDaysBetween(start.since, kstDay(now));
    const tokens = await store.getNumbers(sinceDays.flatMap((d) => [keys.day(d, "in_tokens"), keys.day(d, "out_tokens")]));
    let spentUsd = 0;
    for (let i = 0; i < tokens.length; i += 2) spentUsd += estimateCostUsd(tokens[i], tokens[i + 1]);
    credit = { available: true, ...start, spentUsd, remainingUsd: start.startUsd - spentUsd };
  }

  const [anthropic, feedback, donations] = await Promise.all([
    fetchMonthCost(now),
    store.recent<Feedback>(keys.feedback, 200),
    store.recent<Donation>(keys.donations, 200),
  ]);

  const sum = (list: Donation[]) => list.reduce((s, d) => s + d.price, 0);
  const real = donations.filter((d) => !d.test);
  const test = donations.filter((d) => d.test);

  return Response.json({
    generatedAt: now.toISOString(),
    config: {
      moodEnabled: process.env.MOOD_ENABLED !== "false",
      hasApiKey: Boolean(process.env.ANTHROPIC_API_KEY),
      appSecretSet: Boolean(process.env.APP_SHARED_SECRET),
      persistentStore: isPersistentStore,
      dailyLimitPerInstall: intEnv(process.env.DAILY_LIMIT_PER_INSTALL, 30),
      dailyLimitTotal: intEnv(process.env.DAILY_LIMIT_TOTAL, 2000),
      monthlyBudgetUsd: Number(process.env.MONTHLY_BUDGET_USD) || null,
    },
    usage: { daily, monthEstUsd },
    credit,
    anthropic,
    donations: {
      recent: donations,
      realCount: real.length,
      realWon: sum(real),
      testCount: test.length,
      testWon: sum(test),
    },
    feedback,
  });
}
