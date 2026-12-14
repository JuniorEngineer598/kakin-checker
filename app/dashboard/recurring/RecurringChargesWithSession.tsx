"use client";
import RecurringChargesClient from "./RecurringChargesClient";
import { useDashboardUserId } from "../DashboardAuthProvider";

export default function RecurringChargesWithSession() {
  const userId = useDashboardUserId();

  if (userId === undefined) return <p>読み込み中…</p>;
  if (userId === null) return <p>ログインが必要です。</p>;

  return <RecurringChargesClient key={userId} userId={userId} />;
}
