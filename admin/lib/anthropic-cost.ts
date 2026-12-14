import Anthropic from "@anthropic-ai/sdk";

export type AnthropicCost =
  | { available: false; reason: string }
  | {
      available: true;
      /** 이번 달(UTC) 실제 비용, 달러. 4~24시간 늦게 반영됨 */
      monthUsd: number;
      daily: { date: string; usd: number }[];
      refreshedAt: string | null;
    };

/**
 * Anthropic 사용량·비용 분석 API로 이번 달 실제 비용을 가져옵니다.
 * ANTHROPIC_ADMIN_KEY(sk-ant-admin...)가 있을 때만 동작합니다.
 * (남은 선불 크레딧 잔액은 이 API로 알 수 없음 → 콘솔 결제 화면에서 확인)
 */
export async function fetchMonthCost(now: Date): Promise<AnthropicCost> {
  const adminKey = process.env.ANTHROPIC_ADMIN_KEY?.trim();
  if (!adminKey) {
    return { available: false, reason: "ANTHROPIC_ADMIN_KEY 가 설정되지 않아 실제 청구 비용은 표시하지 않습니다." };
  }

  const client = new Anthropic({ apiKey: adminKey });
  const monthStart = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1));
  const tomorrow = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1));

  try {
    const daily: { date: string; usd: number }[] = [];
    let page = await client.beta.organization.analytics.cost.list({
      starting_at: monthStart.toISOString(),
      ending_at: tomorrow.toISOString(),
      time_bucket_width: "1d",
      order_by: "time",
      order: "asc",
      limit: 1000,
    });
    // 완전한 데이터가 어디까지인지 (첫 페이지 기준)
    const refreshedAt = page.data_refreshed_at;
    for (;;) {
      for (const item of page.data) {
        // amount: 할인 후·크레딧 차감 전 비용, 센트 단위 소수 문자열
        daily.push({ date: item.starting_at.slice(0, 10), usd: Number(item.cost.amount) / 100 });
      }
      if (!page.hasNextPage()) break;
      page = await page.getNextPage();
    }
    return {
      available: true,
      monthUsd: daily.reduce((sum, d) => sum + d.usd, 0),
      daily,
      refreshedAt,
    };
  } catch (error) {
    const status = error instanceof Anthropic.APIError ? ` (${error.status})` : "";
    return { available: false, reason: `Anthropic 비용 정보를 가져오지 못했습니다${status}. 관리자 키를 확인해 주세요.` };
  }
}
