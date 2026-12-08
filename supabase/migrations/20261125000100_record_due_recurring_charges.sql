begin;
create or replace function public.record_due_recurring_charges()
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
   v_user_id uuid := auth.uid();
   v_today date := (now() at time zone 'Asia/Tokyo')::date;
   v_recurring public.recurring_charges%rowtype;
   v_total_inserted_count integer := 0;
   v_next_billing_date date;
   v_charged_dates date[];
   v_next_month_start date;
   v_next_month_last_day date;
   v_inserted_count integer;
begin
   if V_user_id is null then
    raise exception 'ログインが必要です。';
   end if;
   

   for v_recurring in
        select rc.*
        from public.recurring_charges as rc
        where rc.user_id = v_user_id
          and rc.status = 'active'
          and rc.next_billing_date <= v_today
        order by rc.id
        for update of rc
     loop
        v_next_billing_date := v_recurring.next_billing_date;
        v_charged_dates := array[]::date[];

        if v_recurring.billing_cycle = 'days' then
            if v_recurring.interval_days is null or v_recurring.interval_days <= 0 then
            raise exception '課金間隔の設定が不正です。';
            end if;

            while v_next_billing_date <= v_today loop
            -- 最初にv_next_billing_dateをv_charged_dates[]の配列に足す。下で最後に次の課金日v_next_billing_date計算して次回のループでまた検証、追加。
            v_charged_dates := array_append(v_charged_dates, v_next_billing_date);
            v_next_billing_date := v_next_billing_date + v_recurring.interval_days;
            end loop;
            

        elsif v_recurring.billing_cycle = 'monthly' then
            if v_recurring.billing_day is null 
            or v_recurring.billing_day < 1
            or v_recurring.billing_day > 31 then
                raise exception '毎月の課金間隔の設定が不正です。';
            end if;

        while v_next_billing_date <= v_today loop
           v_charged_dates := array_append(v_charged_dates, v_next_billing_date);

           -- 1. 月次の1日目をとる。 例：10月25日　→　11月01日
           v_next_month_start := (
           date_trunc('month', v_next_billing_date::timestamp)
           + interval '1 month'
           )::date;
           -- 2. 1で作った月次の1日目に1 month足して-1して末日とる 例：10月31日　→　11月01日 + 1 month = 12月01日 -1 =11月30日
           v_next_month_last_day :=
               (v_next_month_start + interval '1 month')::date -1;

           -- 3.billing_dayとv_next_month_last_dayを比較して小さいほうを使って足して-1する「-1する理由は2.と同じ」
           v_next_billing_date := v_next_month_start + (
            least(
               v_recurring.billing_day,
               extract(day from v_next_month_last_day)::integer     
            ) -1
           );  
        end loop;    
        end if;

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
        from unnest(v_charged_dates) as dates(charged_date)
        where true
        on conflict (recurring_charge_id, charged_at) do nothing;

        get diagnostics v_inserted_count = row_count;
        v_total_inserted_count := v_total_inserted_count + v_inserted_count;

        update public.recurring_charges as rc
        set
          next_billing_date = v_next_billing_date,
          updated_at = now()
         where rc.id = v_recurring.id
           and rc.user_id = v_user_id;

         if not found then
           raise exception '定期課金の次回課金日を更新できませんでした。';
         end if;     
        end loop;   
      return v_total_inserted_count;
    end;
    $$; 

   revoke execute on function public.record_due_recurring_charges()
   from public, anon;

   grant execute on function public.record_due_recurring_charges()
   to authenticated;

commit;       

