import { test, expect } from "@playwright/test";
import { supabaseAdmin } from "./helpers/supabaseAdmin";

test("ログイン済みの状態で定期課金ページを表示できる", async ({ page }) => {
  await page.goto("/dashboard/recurring");

  await expect(page).toHaveURL("/dashboard/recurring");

  // 初回の読み込み処理が完了するまで待つ
  await expect(
    page.getByRole("button", {
      name: "定期課金を追加",
    }),
  ).toBeEnabled();
});

test.describe("定期課金の操作", () => {
  let testAppId: string | undefined;
  let testUserId: string | undefined;

  test.beforeEach(async () => {
    testAppId = undefined;
    testUserId = undefined;

    const email = process.env.E2E_USER_EMAIL;

    if (!email) {
      throw new Error("テストユーザーのメールアドレスが設定されていません");
    }
    // テストユーザーを取得
    const { data, error } = await supabaseAdmin.auth.admin.listUsers({
      page: 1,
      perPage: 1000,
    });

    if (error) throw error;

    const testUser = data.users.find((user) => user.email === email);

    if (!testUser) {
      throw new Error("テストユーザーが存在しません");
    }

    testUserId = testUser.id;

    //テスト用アプリを作成
    const { data: app, error: appError } = await supabaseAdmin
      .from("apps")
      .insert({
        user_id: testUser.id,
        name: "E2Eテスト用アプリ",
        icon_type: "default",
        icon_key: "gamepad",
      })
      .select("id")
      .single();
    if (appError) throw appError;

    testAppId = app.id;
  });

  test.afterEach(async () => {
    if (!testAppId) return;

    const { error } = await supabaseAdmin
      .from("apps")
      .delete()
      .eq("id", testAppId)
      .select("id")
      .single();

    if (error) throw error;
  });

  test("定期課金の追加モーダルでアプリを選択できる", async ({ page }) => {
    if (!testAppId) {
      throw new Error("テスト用アプリが作成されていません");
    }

    //定期課金ページに移動
    await page.goto("/dashboard/recurring");

    //追加モーダルを開く
    await page
      .getByRole("button", {
        name: "定期課金を追加",
      })
      .click();

    //モーダルの表示を確認
    await expect(
      page.getByRole("heading", {
        name: "定期課金を追加",
      }),
    ).toBeVisible();

    //アプリの選択欄を特定
    const appSelect = page.getByLabel("アプリ");

    //テスト用アプリを選択
    await appSelect.selectOption(testAppId);

    //選択されたアプリのIDを確認
    await expect(appSelect).toHaveValue(testAppId);
  });

  test("定期課金を新規登録すると一覧に反映される", async ({ page }) => {
    if (!testAppId) {
      throw new Error("テスト用アプリが作成されていません");
    }

    // 定期課金ページに移動
    await page.goto("/dashboard/recurring");

    // 追加モーダルを開く
    await page
      .getByRole("button", {
        name: "定期課金を追加",
      })
      .click();

    // アプリを選択
    await page.getByLabel("アプリ").selectOption(testAppId);

    // アイテム名を入力
    await page.getByLabel("アイテム名").fill("E2E月額プラン");

    // 金額を入力
    await page.getByLabel("金額").fill("980");

    // 今日の定期課金の追加を解除
    await page
      .getByRole("checkbox", {
        name: "今日の課金も履歴に追加する",
      })
      .uncheck();

    // 追加ボタンをクリック
    await page
      .getByRole("button", {
        name: "追加",
        exact: true,
      })
      .click();

    //登録した定期課金の行を特定
    const chargeRow = page.getByRole("article").filter({
      hasText: "E2E月額プラン",
    });

    // 登録内容を確認
    await expect(chargeRow).toBeVisible();
    await expect(chargeRow).toContainText("E2Eテスト用アプリ");
    await expect(chargeRow).toContainText("¥980");
  });

  test.describe("登録済みの定期課金の操作", () => {
    async function createTestRecurringCharge(status: "active" | "paused") {
      if (!testAppId || !testUserId) {
        throw new Error("テストデータが準備されていません。");
      }

      //次回課金日を30日後に設定
      const nextBillingDate = new Date();
      nextBillingDate.setDate(nextBillingDate.getDate() + 30);

      const { error } = await supabaseAdmin.from("recurring_charges").insert({
        user_id: testUserId,
        app_id: testAppId,
        item_name: "E2E操作テスト用プラン",
        amount: 980,
        category: "月パス",
        billing_cycle: "days",
        interval_days: 30,
        billing_day: null,
        next_billing_date: nextBillingDate.toISOString().slice(0, 10),
        status,
      });

      if (error) throw error;
    }

    test("定期課金を一時停止できる", async ({ page }) => {
      await createTestRecurringCharge("active");

      await page.goto("/dashboard/recurring/");

      const chargeRow = page.getByRole("article").filter({
        hasText: "E2E操作テスト用プラン",
      });

      //一時停止前の状態を確認
      await expect(chargeRow).toContainText("有効");

      //操作メニューを開く
      await page
        .getByRole("button", {
          name: "E2E操作テスト用プランの操作メニュー",
        })
        .click();

      //一時停止をクリック
      await page.getByRole("button", { name: "一時停止" }).click();

      //操作メニューが閉じたことを確認
      await expect(
        chargeRow.getByRole("button", { name: "一時停止" }),
      ).toHaveCount(0);

      //一時停止後の状態を確認
      await expect(chargeRow).toContainText("一時停止");
    });

    test("定期課金を再開できる", async ({ page }) => {
      await createTestRecurringCharge("paused");

      await page.goto("/dashboard/recurring/");

      const chargeRow = page.getByRole("article").filter({
        hasText: "E2E操作テスト用プラン",
      });

      //一時停止の状態を確認
      await expect(chargeRow).toContainText("一時停止");

      //操作メニューをクリック
      await page
        .getByRole("button", { name: "E2E操作テスト用プランの操作メニュー" })
        .click();

      //メニュー内の再開ボタンをクリック
      await page.getByRole("button", { name: "再開" }).click();

      //再開をクリック
      await page.getByRole("button", { name: "再開", exact: true }).click();

      // 再開モーダルが閉じたことを確認
      await expect(
        page.getByRole("heading", { name: "定期課金を再開" }),
      ).not.toBeVisible();

      //再開後の状態を確認
      await expect(chargeRow).toContainText("有効");
    });

    test("定期課金を消去できる", async ({ page }) => {
      await createTestRecurringCharge("active");

      await page.goto("/dashboard/recurring/");

      const chargeRow = page.getByRole("article").filter({
        hasText: "E2E操作テスト用プラン",
      });

      //消去前に存在を確認
      await expect(chargeRow).toBeVisible();

      // 削除確認ダイアログでOKを押す
      page.once("dialog", async (dialog) => {
        await dialog.accept();
      });

      // ここに操作メニューを開く
      await page.getByRole("button", {
        name: "E2E操作テスト用プランの操作メニュー",
      }).click();

      // 削除ボタンをクリックする
      await page.getByRole("button", {
        name: "削除",
      }).click();

      // 削除した定期課金が一覧から消えたことを確認
      await expect(chargeRow).toHaveCount(0);
    });
  });
});
