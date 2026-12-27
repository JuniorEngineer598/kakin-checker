import { test, expect } from "@playwright/test";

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
