"use server";

import { chargeCategories } from "../../lib/chargeCategories";
import { createClient } from "../../lib/supabase/server";
import type { BillingCycle, ChargeCategory } from "../../lib/types";

export async function createRecurringCharges(input: {
  appId: string;
  itemName: string;
  amount: number;
  category: ChargeCategory;
  billingCycle: BillingCycle;
  nextBillingDate: string;
  intervalDays: number | null;
  billingDay: number | null;
}) {
  const supabase = await createClient();

  const {
    data: { user },
    error: authError,
  } = await supabase.auth.getUser();

  if (authError || !user) {
    throw new Error("ログインが必要です。");
  }

  if (!input || typeof input !== "object" || Array.isArray(input)) {
    throw new Error("定期課金の入力が必要です。");
  }
  const {
    appId,
    itemName,
    amount,
    category,
    billingCycle,
    billingDay,
    nextBillingDate,
    intervalDays,
  } = input;

  if (typeof appId !== "string" || !appId.trim()) {
    throw new Error("アプリを選択してください。");
  }

  const trimmedItemName = typeof itemName === "string" ? itemName.trim() : "";

  if (trimmedItemName.length < 1 || trimmedItemName.length > 20) {
    throw new Error("アイテム名は1文字以上20文字以下で入力してください。");
  }

  if (!Number.isSafeInteger(amount) || amount < 1) {
    throw new Error("金額は1以上の整数で入力してください。");
  }

  if (!chargeCategories.includes(category)) {
    throw new Error("有効なカテゴリーを選んでください。");
  }

  if (billingCycle === "days") {
    if (
      typeof intervalDays !== "number" ||
      !Number.isSafeInteger(intervalDays) ||
      intervalDays < 1
    ) {
      throw new Error("課金間隔は1以上の整数で入力してください。");
    }

    if (billingDay !== null) {
      throw new Error("日数ごとの課金では、毎月の課金日は指定できません。");
    }
  } else if (billingCycle === "monthly") {
    if (
      typeof billingDay !== "number" ||
      !Number.isSafeInteger(billingDay) ||
      billingDay < 1 ||
      billingDay > 31
    ) {
      throw new Error("課金日は1~31日の整数で入力してください。");
    }
    if (intervalDays !== null) {
      throw new Error("毎月の課金日では、日数ごと課金日は指定できません。");
    }
  } else {
    throw new Error("日数ごとの課金では、毎月の課金日は指定できません。");
  }

  if (
    typeof nextBillingDate !== "string" ||
    !/^\d{4}-\d{2}-\d{2}$/.test(nextBillingDate) ||
    nextBillingDate.startsWith("0000-")
  ) {
    throw new Error("次回課金日はYYYY-MM-DD形式で入力してください。");
  }

  const parsedDate = new Date(`${nextBillingDate}T00:00:00z`);

  //実在しない日付を弾く。
  if (
    Number.isNaN(parsedDate.getTime()) ||
    parsedDate.toISOString().slice(0, 10) !== nextBillingDate
  ) {
    throw new Error("次回課金日に実在する日付を指定してください。");
  }

  const { error } = await supabase.from("recurring_charges").insert({
    user_id: user.id,
    app_id: appId,
    item_name: trimmedItemName,
    amount,
    category,
    billing_cycle: billingCycle,
    interval_days: intervalDays,
    billing_day: billingDay,
    next_billing_date: nextBillingDate,
    status: "active",
  });

  if (error) {
    throw new Error("定期課金の登録に失敗しました。");
  }
}

export async function syncDueRecurringCharges() {
  const supabase = await createClient();

  const {
    data: { user },
    error: authError,
  } = await supabase.auth.getUser();

  if (authError || !user) {
    throw new Error("ログインが必要です。");
  }

  const { data, error } = await supabase.rpc("record_due_recurring_charges");

   if (error) {
    throw new Error("定期課金の同期に失敗しました。");
  }
  
  if (typeof data !== "number") {
    throw new Error("定期課金の同期結果を取得できませんでした。");
  }

  return data;
}
