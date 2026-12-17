"use client";

import { useCallback, useEffect, useState } from "react";

// app/api/admin/summary/route.ts 의 응답 모양
type Day = {
  date: string;
  requests: number;
  errors: number;
  limited: number;
  installs: number;
  inTokens: number;
  outTokens: number;
  estUsd: number;
};
type Summary = {
  generatedAt: string;
  config: {
    moodEnabled: boolean;
    hasApiKey: boolean;
    appSecretSet: boolean;
    persistentStore: boolean;
    dailyLimitPerInstall: number;
    dailyLimitTotal: number;
    monthlyBudgetUsd: number | null;
  };
  usage: { daily: Day[]; monthEstUsd: number };
  credit:
    | { available: false }
    | { available: true; startUsd: number; since: string; spentUsd: number; remainingUsd: number };
  anthropic:
    | { available: false; reason: string }
    | { available: true; monthUsd: number; daily: { date: string; usd: number }[]; refreshedAt: string | null };
  donations: {
    recent: { at: string; productId: string; price: number; test: boolean }[];
    realCount: number;
    realWon: number;
    testCount: number;
    testWon: number;
  };
  feedback: { at: string; message: string; appVersion: string | null; from: string }[];
};

const PASSWORD_KEY = "emotune-admin-password";

const usd = (n: number) => `$${n.toFixed(n < 1 ? 3 : 2)}`;
const won = (n: number) => `${n.toLocaleString("ko-KR")}원`;
const when = (iso: string) =>
  new Date(iso).toLocaleString("ko-KR", { month: "numeric", day: "numeric", hour: "2-digit", minute: "2-digit" });

export default function AdminPage() {
  const [password, setPassword] = useState("");
  const [summary, setSummary] = useState<Summary | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);

  const load = useCallback(async (pw: string) => {
    setLoading(true);
    setError(null);
    try {
      const res = await fetch("/api/admin/summary", {
        headers: { authorization: `Bearer ${pw}` },
        cache: "no-store",
      });
      const body = await res.json();
      if (!res.ok) {
        setError(body.error ?? `불러오지 못했습니다 (${res.status})`);
        if (res.status === 401) sessionStorage.removeItem(PASSWORD_KEY);
        setSummary(null);
        return;
      }
      sessionStorage.setItem(PASSWORD_KEY, pw); // 이 탭을 닫으면 사라짐
      setSummary(body);
    } catch {
      setError("서버에 연결하지 못했습니다.");
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    const saved = sessionStorage.getItem(PASSWORD_KEY);
    if (saved) {
      setPassword(saved);
      void load(saved);
    }
  }, [load]);

  return (
    <main>
      <header className="top">
        <img src="/icon-256.png" alt="" />
        <h1>EmoTune 관리자</h1>
        {summary && (
          <>
            <span className="note">{when(summary.generatedAt)} 기준</span>
            <button onClick={() => load(password)} disabled={loading}>
              {loading ? "불러오는 중…" : "새로고침"}
            </button>
            <button
              onClick={() => {
                sessionStorage.removeItem(PASSWORD_KEY);
                setSummary(null);
                setPassword("");
              }}
            >
              잠그기
            </button>
          </>
        )}
      </header>

      {!summary && (
        <section className="card">
          <h2>관리자 비밀번호</h2>
          <form
            onSubmit={(e) => {
              e.preventDefault();
              void load(password);
            }}
          >
            <input
              type="password"
              value={password}
              autoFocus
              onChange={(e) => setPassword(e.target.value)}
              aria-label="관리자 비밀번호"
            />{" "}
            <button className="primary" type="submit" disabled={loading || !password}>
              열기
            </button>
          </form>
          {error && <p className="error">{error}</p>}
        </section>
      )}

      {summary && <Dashboard s={summary} />}
    </main>
  );
}

function Dashboard({ s }: { s: Summary }) {
  const today = s.usage.daily[s.usage.daily.length - 1];
  const budget = s.config.monthlyBudgetUsd;
  // 실제 청구액(반영이 늦음)이 있으면 그것을, 없으면 서버가 센 토큰으로 낸 추정치를 씀
  const monthUsd = s.anthropic.available ? Math.max(s.anthropic.monthUsd, s.usage.monthEstUsd) : s.usage.monthEstUsd;
  const budgetRatio = budget ? Math.min(1, monthUsd / budget) : null;

  return (
    <>
      <Warnings s={s} />

      <div className="tiles">
        <div className="tile">
          <div className="label">오늘 AI 분석</div>
          <div className="value">{today.requests.toLocaleString()}</div>
          <div className="sub">
            하루 한도 {s.config.dailyLimitTotal.toLocaleString()}회 · 실패 {today.errors} · 한도 초과 {today.limited}
          </div>
        </div>
        <div className="tile">
          <div className="label">오늘 사용 기기</div>
          <div className="value">{today.installs.toLocaleString()}</div>
          <div className="sub">기기당 하루 {s.config.dailyLimitPerInstall}회까지</div>
        </div>
        <div className="tile">
          <div className="label">이번 달 키 비용</div>
          <div className="value">{usd(monthUsd)}</div>
          <div className="sub">
            {s.anthropic.available
              ? `Anthropic 청구 ${usd(s.anthropic.monthUsd)} · 서버 추정 ${usd(s.usage.monthEstUsd)}`
              : `서버가 센 토큰으로 낸 추정치`}
          </div>
          {budget && budgetRatio !== null && (
            <>
              <div className="meter" role="img" aria-label={`예산의 ${Math.round(budgetRatio * 100)}% 사용`}>
                <div style={{ width: `${budgetRatio * 100}%` }} />
              </div>
              <div className="sub">
                예산 {usd(budget)} 중 {Math.round(budgetRatio * 100)}% · 남은 예산 {usd(Math.max(0, budget - monthUsd))}
              </div>
            </>
          )}
        </div>
        <div className="tile">
          <div className="label">후원 (실제)</div>
          <div className="value">{won(s.donations.realWon)}</div>
          <div className="sub">
            {s.donations.realCount}건 · 테스트 {s.donations.testCount}건({won(s.donations.testWon)})
          </div>
        </div>
      </div>

      <section className="card">
        <h2>최근 30일 AI 분석 요청</h2>
        <RequestsChart days={s.usage.daily} />
        <details>
          <summary>표로 보기</summary>
          <DailyTable days={s.usage.daily} />
        </details>
      </section>

      <section className="card">
        <h2>Anthropic 키 잔액</h2>
        <CreditBalance credit={s.credit} />
        <p className="note">
          정확한 잔액은 Anthropic API로 읽을 수 없어{" "}
          <a href="https://platform.claude.com/settings/billing" target="_blank" rel="noreferrer">
            콘솔 결제 화면
          </a>
          에서만 볼 수 있습니다. 잔액 알림이나 자동 충전을 켜 두면 서비스가 멈추는 일을 막을 수 있습니다.
          {s.anthropic.available ? (
            <>
              {" "}
              실제 청구 비용은 {s.anthropic.refreshedAt ? `${when(s.anthropic.refreshedAt)}까지` : "아직 데이터 없음"}{" "}
              반영되어 있습니다 (보통 4~24시간 늦음).
            </>
          ) : (
            <> {s.anthropic.reason}</>
          )}
        </p>
      </section>

      <section className="card">
        <h2>사용자 피드백 ({s.feedback.length})</h2>
        {s.feedback.length === 0 ? (
          <p className="note">아직 받은 피드백이 없습니다.</p>
        ) : (
          <table>
            <thead>
              <tr>
                <th>받은 시각</th>
                <th style={{ textAlign: "left" }}>내용</th>
                <th>앱 버전</th>
                <th>보낸 기기</th>
              </tr>
            </thead>
            <tbody>
              {s.feedback.map((f, i) => (
                <tr key={i}>
                  <td>{when(f.at)}</td>
                  <td className="text">{f.message}</td>
                  <td>{f.appVersion ?? "-"}</td>
                  <td title="같은 기기에서 보낸 글은 같은 표시가 됩니다 (기기 정보는 저장하지 않음)">#{f.from}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </section>

      <section className="card">
        <h2>후원 기록</h2>
        <p className="note">
          앱의 후원 화면이 아직 테스트 모드라, 지금 기록은 모두 <span className="badge">테스트</span>입니다. 실제 결제를
          연결하면 Google Play 영수증을 확인한 후원만 실제로 집계합니다.
        </p>
        {s.donations.recent.length > 0 && (
          <table>
            <thead>
              <tr>
                <th>시각</th>
                <th>금액</th>
                <th>상품</th>
                <th>구분</th>
              </tr>
            </thead>
            <tbody>
              {s.donations.recent.map((d, i) => (
                <tr key={i}>
                  <td>{when(d.at)}</td>
                  <td>{won(d.price)}</td>
                  <td>{d.productId}</td>
                  <td>{d.test ? <span className="badge">테스트</span> : "실제"}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </section>
    </>
  );
}

/** 콘솔에서 본 잔액에서 그 뒤 이 서버가 쓴 추정 비용을 뺀 값 */
function CreditBalance({ credit }: { credit: Summary["credit"] }) {
  if (!credit.available) {
    return (
      <p className="note">
        추정 잔액을 보려면 콘솔에서 본 잔액을 Vercel 환경 변수 <code>CREDIT_BALANCE_USD</code>(예: 18.42)에, 그 날짜를{" "}
        <code>CREDIT_BALANCE_AT</code>(예: 2026-12-17)에 넣고 다시 배포하세요. 충전할 때마다 두 값을 새로 넣어 주세요.
      </p>
    );
  }
  const low = credit.remainingUsd < Math.max(1, credit.startUsd * 0.1);
  return (
    <div className="tile" style={{ marginBottom: 10 }}>
      <div className="label">추정 잔액</div>
      <div className={`value${low ? " error" : ""}`}>{usd(Math.max(0, credit.remainingUsd))}</div>
      <div className="sub">
        {credit.since}에 본 잔액 {usd(credit.startUsd)} − 그 뒤 이 앱의 추정 사용액 {usd(credit.spentUsd)}
      </div>
      <div className="sub">
        같은 계정의 크레딧을 다른 곳에서도 쓰면 실제 잔액은 이보다 적습니다.
        {low && " 잔액이 얼마 남지 않았습니다. 콘솔에서 충전해 주세요."}
      </div>
    </div>
  );
}

function Warnings({ s }: { s: Summary }) {
  const items: string[] = [];
  if (!s.config.hasApiKey) items.push("ANTHROPIC_API_KEY 가 없어 앱의 AI 분석이 동작하지 않습니다.");
  if (!s.config.moodEnabled) items.push("MOOD_ENABLED=false 라서 AI 분석을 멈춘 상태입니다.");
  if (!s.config.persistentStore)
    items.push("저장소(Upstash Redis)가 연결되지 않아 통계·피드백이 메모리에만 있습니다. 서버가 다시 시작되면 사라집니다.");
  if (!s.config.appSecretSet)
    items.push("APP_SHARED_SECRET 이 없어 앱이 아닌 곳에서도 분석 API를 부를 수 있습니다. 하루 한도만 보호 장치로 남습니다.");
  if (items.length === 0) return null;
  return (
    <div role="status">
      {items.map((t) => (
        <div className="warn" key={t}>
          ⚠ {t}
        </div>
      ))}
    </div>
  );
}

/** 날짜별 요청 수 막대 그래프 (한 계열이라 범례 없음, 마우스를 올리면 값 표시) */
function RequestsChart({ days }: { days: Day[] }) {
  const [hover, setHover] = useState<number | null>(null);
  const W = 960;
  const H = 220;
  const pad = { top: 16, right: 8, bottom: 28, left: 40 };
  const plotW = W - pad.left - pad.right;
  const plotH = H - pad.top - pad.bottom;
  const max = Math.max(1, ...days.map((d) => d.requests));
  // 요청 수는 정수라 눈금도 정수만 (최소 0·1·2)
  const niceMax = Math.max(2, niceCeil(max));
  const slot = plotW / days.length;
  const barW = Math.max(2, slot - 4); // 막대 사이 간격
  const y = (v: number) => pad.top + plotH - (v / niceMax) * plotH;
  const ticks = [0, niceMax / 2, niceMax].filter(Number.isInteger);

  return (
    <div className="chart">
      <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label="최근 30일 날짜별 AI 분석 요청 수">
        {ticks.map((t) => (
          <g key={t}>
            <line x1={pad.left} x2={W - pad.right} y1={y(t)} y2={y(t)} stroke="#eee" />
            <text x={pad.left - 6} y={y(t) + 4} fontSize="11" textAnchor="end" fill="#5c5c5c">
              {t.toLocaleString()}
            </text>
          </g>
        ))}
        {days.map((d, i) => {
          const x = pad.left + i * slot + (slot - barW) / 2;
          const h = pad.top + plotH - y(d.requests);
          const showLabel = i % 5 === days.length % 5 || i === days.length - 1;
          return (
            <g key={d.date}>
              {d.requests > 0 && (
                <path d={roundedTopBar(x, y(d.requests), barW, h, Math.min(4, barW / 2))} fill="#d6336c" opacity={hover === null || hover === i ? 1 : 0.55} />
              )}
              {/* 막대보다 넓은 투명 영역: 마우스 맞추기 쉽게 */}
              <rect
                x={pad.left + i * slot}
                y={pad.top}
                width={slot}
                height={plotH}
                fill="transparent"
                onMouseEnter={() => setHover(i)}
                onMouseLeave={() => setHover(null)}
              />
              {showLabel && (
                <text x={x + barW / 2} y={H - 8} fontSize="11" textAnchor="middle" fill="#5c5c5c">
                  {i === days.length - 1 ? "오늘" : d.date.slice(5).replace("-", "/")}
                </text>
              )}
            </g>
          );
        })}
      </svg>
      {hover !== null && (
        <div
          className="tip"
          style={{
            left: `${((pad.left + hover * slot + slot / 2) / W) * 100}%`,
            top: `${(y(days[hover].requests) / H) * 100}%`,
          }}
        >
          {days[hover].date} · {days[hover].requests.toLocaleString()}회 · 기기 {days[hover].installs} ·{" "}
          {usd(days[hover].estUsd)}
        </div>
      )}
    </div>
  );
}

function DailyTable({ days }: { days: Day[] }) {
  return (
    <table>
      <thead>
        <tr>
          <th>날짜</th>
          <th>요청</th>
          <th>기기</th>
          <th>실패</th>
          <th>한도 초과</th>
          <th>입력 토큰</th>
          <th>출력 토큰</th>
          <th>추정 비용</th>
        </tr>
      </thead>
      <tbody>
        {[...days].reverse().map((d) => (
          <tr key={d.date}>
            <td>{d.date}</td>
            <td>{d.requests.toLocaleString()}</td>
            <td>{d.installs.toLocaleString()}</td>
            <td>{d.errors}</td>
            <td>{d.limited}</td>
            <td>{d.inTokens.toLocaleString()}</td>
            <td>{d.outTokens.toLocaleString()}</td>
            <td>{usd(d.estUsd)}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}

/** 축 최댓값을 보기 좋은 수(1, 2, 5 × 10^n)로 올림 */
function niceCeil(v: number): number {
  const p = Math.pow(10, Math.floor(Math.log10(v)));
  for (const m of [1, 2, 5, 10]) if (m * p >= v) return m * p;
  return 10 * p;
}

/** 윗모서리만 둥근 막대 (바닥은 기준선에 붙음) */
function roundedTopBar(x: number, top: number, w: number, h: number, r: number): string {
  const rr = Math.min(r, h);
  return `M${x},${top + h}V${top + rr}Q${x},${top} ${x + rr},${top}H${x + w - rr}Q${x + w},${top} ${x + w},${top + rr}V${top + h}Z`;
}
