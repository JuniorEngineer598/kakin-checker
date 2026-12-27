import { defineConfig } from "@playwright/test";
import { loadEnvFile } from "node:process";

loadEnvFile(".env.e2e.local");

const supabaseUrl = process.env.E2E_SUPABASE_URL;
const supabaseKey = process.env.E2E_SUPABASE_PUBLISHABLE_KEY;

if (supabaseUrl !== "http://127.0.0.1:54321" || !supabaseKey) {
  throw new Error("E2E用のSupabase環境変数が正しく設定されていません");
}

export default defineConfig({
  testDir: "./tests/e2e",

  use: {
    baseURL: "http://localhost:3001",
    browserName: "chromium",
  },
  projects: [
    {
      name: "setup",
      testMatch: "**/*.setup.ts",
    },
    {
      name: "chromium",
      testMatch: "**/*.e2e.ts",
      dependencies: ["setup"],
      use: {
        storageState: "playwright/.auth/user.json",
      },
    },
  ],
  webServer: {
    command: "npm run dev -- --port 3001",
    url: "http://localhost:3001",
    reuseExistingServer: false,
    env: {
      NEXT_PUBLIC_SUPABASE_URL: supabaseUrl,
      NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY: supabaseKey,
      E2E_SUPABASE_SECRET_KEY: "",
      E2E_USER_EMAIL: "",
      E2E_USER_PASSWORD: "",
    },
  },
});
