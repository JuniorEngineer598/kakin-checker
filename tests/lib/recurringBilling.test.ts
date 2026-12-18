import { expect, test } from "vitest";
import { getNextBillingDate } from "../../app/lib/recurringBilling";

test("指定した日数後に次回課金日を返す", () => {
  // 入力を渡して、実際の計算処理を動かす
  const result = getNextBillingDate({
    billingCycle: "days",
    intervalDays: 10,
    billingDay: 1,
    baseDate: new Date(2026, 9, 1),
  });

  // 計算結果が、期待する日付と一致するか確認する
  expect(result).toBe("2026-10-11");
});

test("月をまたいで次回課金日を計算できる", () => {
  const result = getNextBillingDate({
    billingCycle: "days",
    intervalDays: 10,
    billingDay: 1,
    baseDate: new Date(2026, 9, 25),
  });

  expect(result).toBe("2026-11-04");
});

test("課金日が未来なら当月の課金日を返す", () => {
  const result = getNextBillingDate({
    billingCycle: "monthly",
    intervalDays: 0,
    billingDay: 15,
    baseDate: new Date(2026, 9, 10),
  });

  expect(result).toBe("2026-10-15");
});

test("課金日が過ぎていれば翌月の課金日を返す", () => {
  const result = getNextBillingDate({
    billingCycle: "monthly",
    intervalDays: 0,
    billingDay: 15,
    baseDate: new Date(2026, 9, 20),
  });

  expect(result).toBe("2026-11-15");
});

test("課金日が当日なら翌月の課金日を返す", () => {
  const result = getNextBillingDate({
    billingCycle: "monthly",
    intervalDays: 0,
    billingDay: 15,
    baseDate: new Date(2026, 9, 15),
  });

  expect(result).toBe("2026-11-15");
});

test("存在しない課金日を月末に補正する", () => {
  const result = getNextBillingDate({
    billingCycle: "monthly",
    intervalDays: 0,
    billingDay: 31,
    baseDate: new Date(2026, 1, 1),
  });

  expect(result).toBe("2026-02-28");
});

test("うるう年の月末に補正する", () => {
  const result = getNextBillingDate({
    billingCycle: "monthly",
    intervalDays: 0,
    billingDay: 31,
    baseDate: new Date(2028, 1, 1),
  });

  expect(result).toBe("2028-02-29");
});

test("年をまたいで計算できる", () => {
  const result = getNextBillingDate({
    billingCycle: "monthly",
    intervalDays: 0,
    billingDay: 15,
    baseDate: new Date(2026, 11, 20),
  });

  expect(result).toBe("2027-01-15");
});