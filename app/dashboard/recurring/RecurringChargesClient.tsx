"use client";

import { useEffect, useState } from "react";
import useSWR from "swr";
import { CalendarClock } from "lucide-react";
import { fetchApps } from "../../lib/apps";
import { createCharge } from "../../lib/charges";
import RecurringChargeResumeModal, {
  type ResumeRecurringChargeInput,
} from "./components/RecurringChargeResumeModal";

import { createRecurringCharges, syncDueRecurringCharges } from "./actions";
import {
  fetchRecurringCharges,
  deleteRecurringCharge,
  updateRecurringChargeStatus,
  updateRecurringChargeSchedule,
} from "../../lib/recurringCharges";
import { formatDateInputValue } from "../../lib/format";
import type { App, RecurringCharge } from "../../lib/types";
import ToastMessage from "../../components/ToastMessage";
import RecurringSummary from "./components/RecurringSummary";
import RecurringChargeList from "./components/RecurringChargeList";
import RecurringChargeAddModal, {
  type AddRecurringChargeInput,
} from "./components/RecurringChargeAddModal";

export default function RecurringChargesClient({ userId }: { userId: string }) {
  const [apps, setApps] = useState<App[]>([]);

  const [isAddModalOpen, setIsAddModalOpen] = useState(false);
  const [openActionMenuId, setOpenActionMenuId] = useState<string | null>(null);
  const [resumeCharge, setResumeCharge] = useState<RecurringCharge | null>(
    null,
  );
  const [appId, setAppId] = useState("");
  const [appLoadErrorMessage, setAppLoadErrorMessage] = useState("");
  const [syncErrorMessage, setSyncErrorMessage] = useState("");
  const [hasFinishedInitialSync, setHasFinishedInitialSync] = useState(false);
  const [toast, setToast] = useState({
    message: "",
    id: 0,
  });

  function getTodayInJapan() {
    return new Date().toLocaleDateString("sv-SE", { timeZone: "Asia/Tokyo" });
  }
  //同期が終わるまで 初回取得を止めるためnullで待たせる。
  const {
    data: recurringCharges = [],
    isLoading: isRecurringChargesLoading,
    error: recurringChargesError,
    mutate: mutateRecurringCharges,
  } = useSWR(
    hasFinishedInitialSync && !appLoadErrorMessage
      ? ["recurring-charges", userId]
      : null,
    fetchRecurringCharges,
  );

  // 初回処理中はSWRの取得がまだ始まらないため、その間も読み込み表示を続ける。
  const isLoading = !hasFinishedInitialSync || isRecurringChargesLoading;
  //アプリと定期課金の取得失敗両方に対応
  const errorMessage =
    appLoadErrorMessage ||
    (recurringChargesError ? "定期課金の一覧を取得できませんでした。" : null);

  useEffect(() => {
    let cancelled = false;
    if (!userId) return;

    const storageKey = `last-recurring-sync-${userId}`;

    async function loadInitialData() {
      try {
        const loadedApps = await fetchApps();
        if (cancelled) return;
        setApps(loadedApps);
        setAppId((current) => current || loadedApps[0]?.id || "");
        setAppLoadErrorMessage("");
        let lastSyncedDate: string | null = null;
        try {
          lastSyncedDate = window.localStorage.getItem(storageKey);
        } catch {
          // 読み取れない場合は、保存日がないものとして同期する。
        }

        const today = getTodayInJapan();

        if (lastSyncedDate !== today) {
          try {
            const insertedCount = await syncDueRecurringCharges();
            if (cancelled) return;
            try {
              localStorage.setItem(storageKey, today);
            } catch {
              // 日付の保存に失敗しても、同期結果(トースト)はそのまま表示する。
            }

            if (insertedCount > 0) {
              setToast((current) => ({
                message: `定期課金の履歴を${insertedCount}件追加しました`,
                id: current.id + 1,
              }));
            }
          } catch {
            if (cancelled) return;
            setSyncErrorMessage("定期課金の同期に失敗しました。");
          }
        }
      } catch {
        if (cancelled) return;
        setApps([]);
        setAppLoadErrorMessage("アプリのデータを取得できませんでした。");
      } finally {
        if (!cancelled) {
          setHasFinishedInitialSync(true);
        }
      }
    }

    loadInitialData();
    return () => {
      cancelled = true;
    };
  }, [userId]);

  useEffect(() => {
    if (!toast.message) return;

    const timerId = window.setTimeout(() => {
      setToast((current) => ({
        ...current,
        message: "",
      }));
    }, 5000);

    return () => window.clearTimeout(timerId);
  }, [toast]);

  const activeRecurringCharges = recurringCharges.filter(
    (charge) => charge.status === "active",
  );

  const totalScheduledAmount = activeRecurringCharges.reduce(
    (total, charge) => total + charge.amount,
    0,
  );

  //定期課金を追加する処理
  async function handleAddRecurringCharge(input: AddRecurringChargeInput) {
    const { shouldAddTodayCharge, ...chargeInput } = input;
    await createRecurringCharges(chargeInput);

    if (shouldAddTodayCharge) {
      try {
        await createCharge({
          appId: chargeInput.appId,
          itemName: chargeInput.itemName,
          amount: chargeInput.amount,
          category: chargeInput.category,
          chargedAt: formatDateInputValue(new Date()),
        });
      } catch {
        window.alert("今日の課金履歴の追加に失敗しました");
      }
    }

    await mutateRecurringCharges();
    setIsAddModalOpen(false);
  }

  //定期課金を削除する処理
  async function handleDeleteRecurringCharge(chargeId: string) {
    const ok = window.confirm("この定期課金を削除しますか？");
    if (!ok) return;

    try {
      await deleteRecurringCharge(chargeId);

      await mutateRecurringCharges();
      setOpenActionMenuId(null);
    } catch {
      window.alert("定期課金の削除に失敗しました");
    }
  }

  //定期課金を一時停止する処理
  async function handlePauseRecurringCharge(chargeId: string) {
    try {
      await updateRecurringChargeStatus(chargeId, "paused");

      await mutateRecurringCharges();
      setOpenActionMenuId(null);
    } catch {
      window.alert("定期課金の一時停止に失敗しました");
    }
  }

  //定期課金を再開する処理
  async function handleResumeRecurringCharge(
    input: ResumeRecurringChargeInput,
  ) {
    if (!resumeCharge) return;

    try {
      await updateRecurringChargeSchedule(resumeCharge.id, {
        billingCycle: input.billingCycle,
        intervalDays: input.intervalDays,
        billingDay: input.billingDay,
        nextBillingDate: input.nextBillingDate,
        status: "active",
      });

      await mutateRecurringCharges();

      setResumeCharge(null);
    } catch {
      window.alert("定期課金の再開に失敗しました");
    }
  }

  return (
    <div className="grid gap-4">
      <div className="inline-flex items-center gap-3">
        <span className="flex h-11 w-11 items-center justify-center rounded-full bg-slate-50 text-blue-600 shadow-[0_14px_35px_-24px_rgba(37,99,235,0.8)]">
          <CalendarClock size={22} strokeWidth={2.2} aria-hidden="true" />
        </span>
        <h1 className="text-2xl font-bold text-slate-950">定期課金</h1>
      </div>

      <RecurringSummary
        totalScheduledAmount={totalScheduledAmount}
        activeCount={activeRecurringCharges.length}
      />
      {syncErrorMessage && (
        <p role="alert" className="text-sm text-rose-600">
          {syncErrorMessage}
        </p>
      )}
      <RecurringChargeList
        recurringCharges={recurringCharges}
        apps={apps}
        isLoading={isLoading}
        errorMessage={errorMessage}
        openActionMenuId={openActionMenuId}
        onAdd={() => setIsAddModalOpen(true)}
        onToggleActionMenu={(id) =>
          setOpenActionMenuId((current) => (current === id ? null : id))
        }
        onPause={handlePauseRecurringCharge}
        onResumeRequest={(charge) => {
          setResumeCharge(charge);
          setOpenActionMenuId(null);
        }}
        onDelete={handleDeleteRecurringCharge}
      />

      {isAddModalOpen ? (
        <RecurringChargeAddModal
          apps={apps}
          onAppIdChange={setAppId}
          appId={appId}
          onClose={() => setIsAddModalOpen(false)}
          onAdd={handleAddRecurringCharge}
        />
      ) : null}

      {resumeCharge ? (
        <RecurringChargeResumeModal
          charge={resumeCharge}
          onClose={() => setResumeCharge(null)}
          onResume={handleResumeRecurringCharge}
        />
      ) : null}

      <ToastMessage key={toast.id} message={toast.message} />
    </div>
  );
}
