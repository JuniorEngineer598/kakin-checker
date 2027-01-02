import { createClient } from "@supabase/supabase-js";

const supabaseUrl = process.env.E2E_SUPABASE_URL;
const secretKey = process.env.E2E_SUPABASE_SECRET_KEY;

if (supabaseUrl !== "http://127.0.0.1:54321" || !secretKey) {
  throw new Error("テスト用Supabaseの接続設定が正しくありません");
}

export const supabaseAdmin = createClient(supabaseUrl, secretKey, {
  auth: {
    autoRefreshToken: false,
    persistSession: false,
  },
});