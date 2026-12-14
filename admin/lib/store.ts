// 저장소: Vercel Marketplace의 Upstash Redis. 연결 정보가 없으면 메모리(로컬 시험용).
//
// 저장하는 것 (모두 익명)
// - 날짜별 숫자: 분석 요청 수, 실패 수, 한도 초과 수, 입력·출력 토큰 수
// - 날짜별 사용 기기 수: 설치 ID를 HyperLogLog에 넣어 '대략 몇 대'만 셈 (ID 자체는 꺼낼 수 없음)
// - 피드백 글, 후원 기록 (최근 1000건)
// 일기 본문은 어디에도 저장하지 않습니다.
import { Redis } from "@upstash/redis";

const DAY_TTL = 400 * 24 * 60 * 60; // 날짜별 통계는 400일 보관
const LIST_MAX = 1000;

export interface Store {
  incr(key: string, by?: number, ttlSec?: number): Promise<number>;
  getNumbers(keys: string[]): Promise<number[]>;
  addToCount(key: string, member: string, ttlSec?: number): Promise<void>;
  countMembers(key: string): Promise<number>;
  pushRecent(key: string, value: object): Promise<void>;
  recent<T>(key: string, limit: number): Promise<T[]>;
}

class RedisStore implements Store {
  constructor(private redis: Redis) {}

  async incr(key: string, by = 1, ttlSec = DAY_TTL) {
    const value = await this.redis.incrby(key, by);
    if (value === by) await this.redis.expire(key, ttlSec); // 처음 만든 키에만 만료 설정
    return value;
  }

  async getNumbers(keys: string[]) {
    if (keys.length === 0) return [];
    const values = await this.redis.mget<(number | string | null)[]>(...keys);
    return values.map((v) => Number(v ?? 0));
  }

  async addToCount(key: string, member: string, ttlSec = DAY_TTL) {
    await this.redis.pfadd(key, member);
    await this.redis.expire(key, ttlSec);
  }

  async countMembers(key: string) {
    return this.redis.pfcount(key);
  }

  async pushRecent(key: string, value: object) {
    await this.redis.lpush(key, JSON.stringify(value));
    await this.redis.ltrim(key, 0, LIST_MAX - 1);
  }

  async recent<T>(key: string, limit: number) {
    const raw = await this.redis.lrange<string | T>(key, 0, limit - 1);
    // Upstash 클라이언트는 JSON 문자열을 자동으로 객체로 바꿔 줄 때가 있음
    return raw.map((r) => (typeof r === "string" ? (JSON.parse(r) as T) : r));
  }
}

class MemoryStore implements Store {
  private numbers = new Map<string, number>();
  private sets = new Map<string, Set<string>>();
  private lists = new Map<string, string[]>();

  async incr(key: string, by = 1) {
    const value = (this.numbers.get(key) ?? 0) + by;
    this.numbers.set(key, value);
    return value;
  }
  async getNumbers(keys: string[]) {
    return keys.map((k) => this.numbers.get(k) ?? 0);
  }
  async addToCount(key: string, member: string) {
    if (!this.sets.has(key)) this.sets.set(key, new Set());
    this.sets.get(key)!.add(member);
  }
  async countMembers(key: string) {
    return this.sets.get(key)?.size ?? 0;
  }
  async pushRecent(key: string, value: object) {
    const list = this.lists.get(key) ?? [];
    list.unshift(JSON.stringify(value));
    this.lists.set(key, list.slice(0, LIST_MAX));
  }
  async recent<T>(key: string, limit: number) {
    return (this.lists.get(key) ?? []).slice(0, limit).map((r) => JSON.parse(r) as T);
  }
}

function createStore(): Store {
  const url = process.env.KV_REST_API_URL || process.env.UPSTASH_REDIS_REST_URL;
  const token = process.env.KV_REST_API_TOKEN || process.env.UPSTASH_REDIS_REST_TOKEN;
  if (url && token) return new RedisStore(new Redis({ url, token }));
  return new MemoryStore();
}

/** 저장소가 실제 Redis인지 (관리자 페이지에 '메모리 저장 중' 경고를 띄우는 데 사용) */
export const isPersistentStore = Boolean(
  (process.env.KV_REST_API_URL || process.env.UPSTASH_REDIS_REST_URL) &&
    (process.env.KV_REST_API_TOKEN || process.env.UPSTASH_REDIS_REST_TOKEN),
);

// 개발 서버의 코드 새로고침에도 메모리 저장소가 유지되도록 전역에 보관
const globalForStore = globalThis as unknown as { emotuneStore?: Store };
export const store: Store = globalForStore.emotuneStore ?? createStore();
globalForStore.emotuneStore = store;

/** 키 이름 모음 */
export const keys = {
  day: (day: string, name: "requests" | "errors" | "limited" | "in_tokens" | "out_tokens") =>
    `stats:${day}:${name}`,
  installs: (day: string) => `stats:${day}:installs`,
  installCount: (day: string, installHash: string) => `rate:${day}:${installHash}`,
  feedback: "feedback",
  donations: "donations",
};
