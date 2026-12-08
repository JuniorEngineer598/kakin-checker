


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE EXTENSION IF NOT EXISTS "pg_stat_statements" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "pgcrypto" WITH SCHEMA "extensions";






CREATE EXTENSION IF NOT EXISTS "supabase_vault" WITH SCHEMA "vault";






CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA "extensions";






CREATE OR REPLACE FUNCTION "public"."record_recurring_charges"("p_recurring_charge_id" "uuid", "p_expected_next_billing_date" "date", "p_expected_updated_at" timestamp with time zone, "p_charged_dates" "date"[], "p_next_billing_date" "date") RETURNS integer
    LANGUAGE "plpgsql"
    SET "search_path" TO ''
    AS $$
declare
  v_recurring public.recurring_charges%rowtype;
  v_inserted_count integer := 0;
  v_today date := (now() at time zone 'Asia/Tokyo')::date;
  v_expected_date date; -- 本来の課金日
  v_charged_date date;  -- 配列から取り出した課金日
  v_next_month_start date;    -- 翌月の1日
  v_next_month_last_day date; -- 翌月の末日

begin

  -- [1] 検証
  -- 対象・認証・状態・競合・入力値・請求間隔を確認する
  
  -- 本人の定期課金を取得して、変数に入れる
  select *
  into v_recurring
  from public.recurring_charges
  where id = p_recurring_charge_id
    and user_id = auth.uid()
  for update;

  -- 対象がなければ、エラーにして処理を止める
  if not found then
    raise exception '対象の定期課金が見つかりません';
  end if;

    -- 停止中なら、追加せずに終了する
  if v_recurring.status <> 'active' then
    return 0;
  end if;

  -- DBの現在の次回課金日・更新日時が、
  -- アプリの取得時（計算前）の値と違う場合は、追加せずに終了する
  if v_recurring.next_billing_date
       is distinct from p_expected_next_billing_date
     or v_recurring.updated_at
       is distinct from p_expected_updated_at then
    return 0;
  end if;

    -- 課金日の配列が未指定、または空ならエラーにする
  if p_charged_dates is null
     or cardinality(p_charged_dates) = 0 then
    raise exception '保存する課金日が指定されていません';
  end if;

  -- 更新用の次回課金日が未指定ならエラーにする
  if p_next_billing_date is null then
    raise exception '新しい次回課金日が指定されていません';
  end if;

    -- 保存する課金日の中に、未指定や範囲外の日付があれば止める
  if exists (
    select 1
    from unnest(p_charged_dates) as dates(charged_date)
    where charged_date is null
       or charged_date < v_recurring.next_billing_date
       or charged_date > v_today
  ) then
    raise exception '保存する課金日に、未指定または範囲外の日付があります';
  end if;

  -- 新しい次回課金日は、今日より後であること
  if p_next_billing_date <= v_today then
    raise exception '新しい次回課金日は、今日より後の日付が必要です';
  end if;

    -- 日数サイクルの検証ここから
  if v_recurring.billing_cycle = 'days' then
    if v_recurring.interval_days is null
       or v_recurring.interval_days <= 0 then
      raise exception '課金間隔の設定が不正です';
    end if;

    v_expected_date := v_recurring.next_billing_date;

    foreach v_charged_date in array p_charged_dates loop
      -- 本来の課金日と違えば止める
      if v_charged_date is distinct from v_expected_date then
        raise exception '課金日が設定された間隔と一致しません';
      end if;

      -- 次に確認する課金日へ進む
      v_expected_date :=
        v_expected_date + v_recurring.interval_days;
    end loop;

    -- 配列を確認し終えた後の日付「未来の課金日」が、新しい次回課金日と一致するか
    if p_next_billing_date is distinct from v_expected_date then
      raise exception '新しい次回課金日が課金間隔と一致しません';
    end if;
  end if;

    -- 月次サイクルの検証ここから
  if v_recurring.billing_cycle = 'monthly' then
    if v_recurring.billing_day is null
       or v_recurring.billing_day < 1
       or v_recurring.billing_day > 31 then
      raise exception '毎月の課金日の設定が不正です';
    end if;

    v_expected_date := v_recurring.next_billing_date;

    foreach v_charged_date in array p_charged_dates loop
      if v_charged_date is distinct from v_expected_date then
        raise exception '課金日が毎月の設定と一致しません';
      end if;

      -- 今の課金日の月を1日にそろえて、1か月足す
      v_next_month_start := (
        date_trunc('month', v_expected_date::timestamp)
        + interval '1 month'
      )::date;

      -- 翌月の1日にさらに1か月足して、1日戻すと翌月の末日になる
      v_next_month_last_day :=
        (v_next_month_start + interval '1 month')::date - 1;

      -- 指定日が存在しない月は、月末日に合わせる
      v_expected_date := v_next_month_start + (
        least(
          v_recurring.billing_day,
          extract(day from v_next_month_last_day)::integer
        ) - 1
      );
    end loop;

    --配列を確認し終えた後の日付「未来の課金日」が、新しい次回課金日と一致するか
    if p_next_billing_date is distinct from v_expected_date then
      raise exception '新しい次回課金日が毎月の設定と一致しません';
    end if;
  end if;


  -- [2] 保存と更新ここから
  -- 課金日ごとに、定期課金の情報を使って履歴を保存する
 insert into public.charges (
    user_id,
    app_id,
    recurring_charge_id,
    item_name,
    amount,
    category,
    charged_at
  )
  select
    v_recurring.user_id,
    v_recurring.app_id,
    v_recurring.id,
    v_recurring.item_name,
    v_recurring.amount,
    v_recurring.category,
    dates.charged_date
  from unnest(p_charged_dates) as dates(charged_date)
  where true
  on conflict (recurring_charge_id, charged_at) do nothing;

  -- 今回、実際に追加できた件数を変数に入れる
  get diagnostics v_inserted_count = row_count;


    -- 対象の定期課金の、次回課金日と更新日時を更新する
  update public.recurring_charges
  set
    next_billing_date = p_next_billing_date,
    updated_at = now()
  where id = v_recurring.id
    and user_id = auth.uid();

  -- 対象の行を更新できなかった場合は、エラーで止める
  if not found then
    raise exception '定期課金の次回課金日を更新できませんでした';
  end if;

  -- 今回、実際に追加した課金履歴の件数を返す
  -- ============================================================
  return v_inserted_count;
end;
$$;


ALTER FUNCTION "public"."record_recurring_charges"("p_recurring_charge_id" "uuid", "p_expected_next_billing_date" "date", "p_expected_updated_at" timestamp with time zone, "p_charged_dates" "date"[], "p_next_billing_date" "date") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."rls_auto_enable"() RETURNS "event_trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'pg_catalog'
    AS $$
DECLARE
  cmd record;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        EXECUTE format('alter table if exists %s enable row level security', cmd.object_identity);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$$;


ALTER FUNCTION "public"."rls_auto_enable"() OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."apps" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "name" "text" NOT NULL,
    "icon_type" "text" DEFAULT 'default'::"text" NOT NULL,
    "icon_key" "text",
    "icon_url" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "apps_icon_type_check" CHECK (("icon_type" = ANY (ARRAY['default'::"text", 'upload'::"text"]))),
    CONSTRAINT "apps_icon_value_check" CHECK (((("icon_type" = 'default'::"text") AND ("icon_key" IS NOT NULL) AND ("icon_url" IS NULL)) OR (("icon_type" = 'upload'::"text") AND ("icon_key" IS NULL) AND ("icon_url" IS NOT NULL)))),
    CONSTRAINT "apps_name_not_empty" CHECK (("char_length"(TRIM(BOTH FROM "name")) > 0))
);


ALTER TABLE "public"."apps" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."charge_templates" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "app_id" "uuid" NOT NULL,
    "item_name" "text" NOT NULL,
    "amount" integer NOT NULL,
    "category" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "charge_templates_amount_positive" CHECK (("amount" > 0)),
    CONSTRAINT "charge_templates_category_check" CHECK (("category" = ANY (ARRAY['ガチャ石'::"text", '月パス'::"text", 'サブスク'::"text", 'スキン'::"text", 'アイテム'::"text", 'その他'::"text"]))),
    CONSTRAINT "charge_templates_item_name_not_empty" CHECK (("char_length"(TRIM(BOTH FROM "item_name")) > 0))
);


ALTER TABLE "public"."charge_templates" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."charges" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "app_id" "uuid" NOT NULL,
    "item_name" "text" NOT NULL,
    "amount" integer NOT NULL,
    "category" "text" NOT NULL,
    "charged_at" "date" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "recurring_charge_id" "uuid",
    CONSTRAINT "charges_amount_positive" CHECK (("amount" > 0)),
    CONSTRAINT "charges_category_check" CHECK (("category" = ANY (ARRAY['ガチャ石'::"text", '月パス'::"text", 'サブスク'::"text", 'スキン'::"text", 'アイテム'::"text", 'その他'::"text"]))),
    CONSTRAINT "charges_item_name_not_empty" CHECK (("char_length"(TRIM(BOTH FROM "item_name")) > 0))
);


ALTER TABLE "public"."charges" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."recurring_charges" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "app_id" "uuid" NOT NULL,
    "item_name" "text" NOT NULL,
    "amount" integer NOT NULL,
    "category" "text" NOT NULL,
    "next_billing_date" "date" NOT NULL,
    "interval_days" integer DEFAULT 30,
    "status" "text" DEFAULT 'active'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "billing_cycle" "text" DEFAULT 'days'::"text" NOT NULL,
    "billing_day" integer,
    CONSTRAINT "recurring_charges_amount_positive" CHECK (("amount" > 0)),
    CONSTRAINT "recurring_charges_billing_cycle_check" CHECK (("billing_cycle" = ANY (ARRAY['days'::"text", 'monthly'::"text"]))),
    CONSTRAINT "recurring_charges_billing_rule_check" CHECK (((("billing_cycle" = 'days'::"text") AND ("interval_days" IS NOT NULL) AND ("interval_days" > 0) AND ("billing_day" IS NULL)) OR (("billing_cycle" = 'monthly'::"text") AND ("interval_days" IS NULL) AND ("billing_day" IS NOT NULL) AND (("billing_day" >= 1) AND ("billing_day" <= 31))))),
    CONSTRAINT "recurring_charges_category_check" CHECK (("category" = ANY (ARRAY['ガチャ石'::"text", '月パス'::"text", 'サブスク'::"text", 'スキン'::"text", 'アイテム'::"text", 'その他'::"text"]))),
    CONSTRAINT "recurring_charges_interval_days_positive" CHECK (("interval_days" > 0)),
    CONSTRAINT "recurring_charges_item_name_not_empty" CHECK (("char_length"(TRIM(BOTH FROM "item_name")) > 0)),
    CONSTRAINT "recurring_charges_status_check" CHECK (("status" = ANY (ARRAY['active'::"text", 'paused'::"text"])))
);


ALTER TABLE "public"."recurring_charges" OWNER TO "postgres";


ALTER TABLE ONLY "public"."apps"
    ADD CONSTRAINT "apps_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."charge_templates"
    ADD CONSTRAINT "charge_templates_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."charges"
    ADD CONSTRAINT "charges_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."charges"
    ADD CONSTRAINT "charges_recurring_charge_date_unique" UNIQUE ("recurring_charge_id", "charged_at");



ALTER TABLE ONLY "public"."recurring_charges"
    ADD CONSTRAINT "recurring_charges_pkey" PRIMARY KEY ("id");



CREATE INDEX "apps_user_id_created_at_idx" ON "public"."apps" USING "btree" ("user_id", "created_at" DESC);



CREATE INDEX "charge_templates_user_id_app_id_idx" ON "public"."charge_templates" USING "btree" ("user_id", "app_id");



CREATE INDEX "charges_user_id_app_id_charged_at_idx" ON "public"."charges" USING "btree" ("user_id", "app_id", "charged_at" DESC);



CREATE INDEX "charges_user_id_charged_at_idx" ON "public"."charges" USING "btree" ("user_id", "charged_at" DESC);



CREATE INDEX "recurring_charges_user_id_next_billing_date_idx" ON "public"."recurring_charges" USING "btree" ("user_id", "next_billing_date");



ALTER TABLE ONLY "public"."apps"
    ADD CONSTRAINT "apps_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."charge_templates"
    ADD CONSTRAINT "charge_templates_app_id_fkey" FOREIGN KEY ("app_id") REFERENCES "public"."apps"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."charge_templates"
    ADD CONSTRAINT "charge_templates_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."charges"
    ADD CONSTRAINT "charges_app_id_fkey" FOREIGN KEY ("app_id") REFERENCES "public"."apps"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."charges"
    ADD CONSTRAINT "charges_recurring_charge_id_fkey" FOREIGN KEY ("recurring_charge_id") REFERENCES "public"."recurring_charges"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."charges"
    ADD CONSTRAINT "charges_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."recurring_charges"
    ADD CONSTRAINT "recurring_charges_app_id_fkey" FOREIGN KEY ("app_id") REFERENCES "public"."apps"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."recurring_charges"
    ADD CONSTRAINT "recurring_charges_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



CREATE POLICY "Users can manage own apps" ON "public"."apps" TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id")) WITH CHECK ((( SELECT "auth"."uid"() AS "uid") = "user_id"));



CREATE POLICY "Users can manage own charge templates" ON "public"."charge_templates" TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id")) WITH CHECK (((( SELECT "auth"."uid"() AS "uid") = "user_id") AND (EXISTS ( SELECT 1
   FROM "public"."apps"
  WHERE (("apps"."id" = "charge_templates"."app_id") AND ("apps"."user_id" = ( SELECT "auth"."uid"() AS "uid")))))));



CREATE POLICY "Users can manage own charges" ON "public"."charges" TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id")) WITH CHECK (((( SELECT "auth"."uid"() AS "uid") = "user_id") AND (EXISTS ( SELECT 1
   FROM "public"."apps"
  WHERE (("apps"."id" = "charges"."app_id") AND ("apps"."user_id" = ( SELECT "auth"."uid"() AS "uid"))))) AND (("recurring_charge_id" IS NULL) OR (EXISTS ( SELECT 1
   FROM "public"."recurring_charges"
  WHERE (("recurring_charges"."id" = "charges"."recurring_charge_id") AND ("recurring_charges"."user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("recurring_charges"."app_id" = "charges"."app_id")))))));



CREATE POLICY "Users can manage own recurring charges" ON "public"."recurring_charges" TO "authenticated" USING ((( SELECT "auth"."uid"() AS "uid") = "user_id")) WITH CHECK (((( SELECT "auth"."uid"() AS "uid") = "user_id") AND (EXISTS ( SELECT 1
   FROM "public"."apps"
  WHERE (("apps"."id" = "recurring_charges"."app_id") AND ("apps"."user_id" = ( SELECT "auth"."uid"() AS "uid")))))));



ALTER TABLE "public"."apps" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."charge_templates" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."charges" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."recurring_charges" ENABLE ROW LEVEL SECURITY;




ALTER PUBLICATION "supabase_realtime" OWNER TO "postgres";


GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";






















































































































































REVOKE ALL ON FUNCTION "public"."record_recurring_charges"("p_recurring_charge_id" "uuid", "p_expected_next_billing_date" "date", "p_expected_updated_at" timestamp with time zone, "p_charged_dates" "date"[], "p_next_billing_date" "date") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."record_recurring_charges"("p_recurring_charge_id" "uuid", "p_expected_next_billing_date" "date", "p_expected_updated_at" timestamp with time zone, "p_charged_dates" "date"[], "p_next_billing_date" "date") TO "authenticated";
GRANT ALL ON FUNCTION "public"."record_recurring_charges"("p_recurring_charge_id" "uuid", "p_expected_next_billing_date" "date", "p_expected_updated_at" timestamp with time zone, "p_charged_dates" "date"[], "p_next_billing_date" "date") TO "service_role";



GRANT ALL ON FUNCTION "public"."rls_auto_enable"() TO "anon";
GRANT ALL ON FUNCTION "public"."rls_auto_enable"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."rls_auto_enable"() TO "service_role";


















GRANT ALL ON TABLE "public"."apps" TO "anon";
GRANT ALL ON TABLE "public"."apps" TO "authenticated";
GRANT ALL ON TABLE "public"."apps" TO "service_role";



GRANT ALL ON TABLE "public"."charge_templates" TO "anon";
GRANT ALL ON TABLE "public"."charge_templates" TO "authenticated";
GRANT ALL ON TABLE "public"."charge_templates" TO "service_role";



GRANT ALL ON TABLE "public"."charges" TO "anon";
GRANT ALL ON TABLE "public"."charges" TO "authenticated";
GRANT ALL ON TABLE "public"."charges" TO "service_role";



GRANT ALL ON TABLE "public"."recurring_charges" TO "anon";
GRANT ALL ON TABLE "public"."recurring_charges" TO "authenticated";
GRANT ALL ON TABLE "public"."recurring_charges" TO "service_role";









ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";



































