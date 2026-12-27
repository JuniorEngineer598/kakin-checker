import { test as setup, expect } from "@playwright/test";
import { createClient } from "@supabase/supabase-js";

const supabaseUrl = process.env.E2E_SUPABASE_URL;
const secretKey = process.env.E2E_SUPABASE_SECRET_KEY;

if (supabaseUrl !== "http://127.0.0.1:54321" || !secretKey) {
  throw new Error("テスト用Supabaseの接続設定が正しくありません");
}

const supabaseAdmin = createClient(supabaseUrl, secretKey, {
  auth: {
    autoRefreshToken: false,
    persistSession: false,
  },
});

setup("テストユーザーを準備する", async () => {
  const email = process.env.E2E_USER_EMAIL;
  const password = process.env.E2E_USER_PASSWORD;

  if (!email || !password) {
    throw new Error("テストユーザーの環境変数が設定されていません");
  }

  // ユーザー一覧を取得
  const { data, error } = await supabaseAdmin.auth.admin.listUsers({
    page: 1,
    perPage: 1000,
  });

  if (error) {
    throw error;
  }

  // テストユーザーが存在するか確認
  const userExists = data.users.some((user) => user.email === email);

  if (userExists) return;

  // テストユーザーを新規作成
  const { error: createError } = await supabaseAdmin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
  });

  if (createError) {
    throw createError;
  }
});

setup("テストユーザーでログインする", async ({ page }) => {
  const email = process.env.E2E_USER_EMAIL;
  const password = process.env.E2E_USER_PASSWORD;

  if (!email || !password) {
    throw new Error("テストユーザーの環境変数が設定されていません");
  }

  // ログインページに移動
  await page.goto("/login");

  // メールアドレスとパスワードを入力
  await page.getByLabel("メールアドレス").fill(email);
  await page.getByPlaceholder("パスワードを入力").fill(password);

  // ログインボタンをクリック
  await page
    .getByRole("button", {
      name: "ログイン",
      exact: true,
    })
    .click();

  // ダッシュボードへの遷移を確認
  await expect(page).toHaveURL("/dashboard");

  // ホーム画面の表示を確認
  await expect(page.getByRole("heading", { name: "ホーム" })).toBeVisible();

  // ローカルテストユーザーの認証状態を保存
  await page.context().storageState({
    path: "playwright/.auth/user.json",
  });
});
