import { test } from "node:test";
import assert from "node:assert/strict";
import {
  estimateCostUsd,
  intEnv,
  isValidInstallId,
  kstDay,
  kstDaysBetween,
  parseCreditStart,
  parseScores,
  recentKstDays,
} from "./rules.ts";

test("kstDay: UTC 15시 이후는 한국 날짜로 다음 날", () => {
  assert.equal(kstDay(new Date("2026-12-14T14:59:00Z")), "2026-12-14");
  assert.equal(kstDay(new Date("2026-12-14T15:00:00Z")), "2026-12-15");
});

test("recentKstDays: 오래된 날 먼저, 마지막이 오늘", () => {
  const days = recentKstDays(new Date("2026-12-15T03:00:00Z"), 3);
  assert.deepEqual(days, ["2026-12-13", "2026-12-14", "2026-12-15"]);
});

test("estimateCostUsd: Haiku 5.5 가격", () => {
  assert.equal(estimateCostUsd(1_000_000, 0), 0.1);
  assert.equal(estimateCostUsd(0, 1_000_000), 0.5);
});

test("intEnv: 잘못된 값은 기본값", () => {
  assert.equal(intEnv(undefined, 30), 30);
  assert.equal(intEnv("abc", 30), 30);
  assert.equal(intEnv("-1", 30), 30);
  assert.equal(intEnv("50", 30), 50);
});

test("isValidInstallId", () => {
  assert.ok(isValidInstallId("3f2b9c1e-aaaa-4bbb-8ccc-1234567890ab"));
  assert.ok(!isValidInstallId("short"));
  assert.ok(!isValidInstallId("has space in it ok"));
  assert.ok(!isValidInstallId(123));
});

test("parseScores: 1~10 정수만 통과", () => {
  assert.deepEqual(parseScores('{"energy":3,"mood":9}'), { energy: 3, mood: 9 });
  assert.equal(parseScores('{"energy":0,"mood":5}'), null);
  assert.equal(parseScores('{"energy":3.5,"mood":5}'), null);
  assert.equal(parseScores("not json"), null);
  assert.equal(parseScores('{"energy":3}'), null);
});

test("kstDaysBetween: 양 끝 포함, 달이 바뀌어도 이어짐", () => {
  assert.deepEqual(kstDaysBetween("2026-11-30", "2026-12-02"), ["2026-11-30", "2026-12-01", "2026-12-02"]);
  assert.deepEqual(kstDaysBetween("2026-12-02", "2026-12-02"), ["2026-12-02"]);
  assert.deepEqual(kstDaysBetween("2026-12-03", "2026-12-02"), []);
});

test("parseCreditStart: 잔액·날짜가 올바를 때만 출발점을 만듦", () => {
  const today = "2026-12-17";
  assert.deepEqual(parseCreditStart(" 18.5 ", "2026-12-10", today), { startUsd: 18.5, since: "2026-12-10" });
  assert.deepEqual(parseCreditStart("0", today, today), { startUsd: 0, since: today });
  assert.equal(parseCreditStart(undefined, "2026-12-10", today), null);
  assert.equal(parseCreditStart("", "2026-12-10", today), null);
  assert.equal(parseCreditStart("abc", "2026-12-10", today), null);
  assert.equal(parseCreditStart("-1", "2026-12-10", today), null);
  assert.equal(parseCreditStart("10", undefined, today), null);
  assert.equal(parseCreditStart("10", "2026/12/10", today), null);
  assert.equal(parseCreditStart("10", "2026-12-18", today), null); // 미래
  assert.equal(parseCreditStart("10", "2025-01-01", today), null); // 보관 기간(400일)보다 오래됨
});
