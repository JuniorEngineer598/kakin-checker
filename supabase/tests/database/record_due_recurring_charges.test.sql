begin;

set local search_path = public, extensions;

select plan(17);

select ok(
  to_regprocedure('public.record_due_recurring_charges()') is not null,
  '引数なしの定期課金RPCが存在する'
);

-- 1. テスト用ユーザー
insert into auth.users (id, email)
values (
  '10000000-0000-4000-8000-000000000001',
  'recurring-pgtap@example.test'
),
(
 '10000000-0000-4000-8000-000000000010',
  'recurring-other-user@example.test' 
);

insert into public.apps (id, user_id, name, icon_type, icon_key)
values (
  '10000000-0000-4000-8000-000000000002',
  '10000000-0000-4000-8000-000000000001',
  'テスト用アプリ',
  'default',
  'gamepad'
);
insert into public.recurring_charges (
  id, user_id, app_id, item_name, amount, category,
  billing_cycle, interval_days, billing_day, next_billing_date, status
)
values (
  '10000000-0000-4000-8000-000000000006',
  '10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  '停止中の定期課金',
  500,
  'サブスク',
  'days',
  2,
  null,
  (now() at time zone 'Asia/Tokyo')::date - 6,
  'paused'
),
(
  '10000000-0000-4000-8000-000000000003',
  '10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  'テスト用定期課金',
  500,
  'サブスク',
  'days',
  2,
  null,
  (now() at time zone 'Asia/Tokyo')::date - 6,
  'active'
),
(
  '10000000-0000-4000-8000-000000000007',
  '10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  '期限前の定期課金',
  500,
  'サブスク',
  'days',
  2,
  null,
  (now() at time zone 'Asia/Tokyo')::date + 2,
  'active'
);


--管理者モード（RLS無視）から、一般のログインユーザー権限（RLS有効）へ切り替える
set local role authenticated;
set local  request.jwt.claim.sub = '10000000-0000-4000-8000-000000000001';

select is(
  public.record_due_recurring_charges(),
  4,
  '期限がきた課金履歴を4件追加する'
);

select results_eq(
  $$
    select charged_at
    from public.charges
    where recurring_charge_id = '10000000-0000-4000-8000-000000000003'
    order by charged_at
  $$,
  array[
    (now() at time zone 'Asia/Tokyo')::date - 6,
    (now() at time zone 'Asia/Tokyo')::date - 4,
    (now() at time zone 'Asia/Tokyo')::date - 2,
    (now() at time zone 'Asia/Tokyo')::date
  ],
  '6日前、4日前、2日前、今日の課金履歴が追加される'
);

select results_eq(
  $$
    select next_billing_date
    from public.recurring_charges
    where id = '10000000-0000-4000-8000-000000000003'
  $$,
  array[(now() at time zone 'Asia/Tokyo')::date + 2],
  '次回課金日が日本時間の2日後に更新される'
);

select is(
  public.record_due_recurring_charges(),
  0,
  'もう一度実行しても追加件数は0件'
);

select is(
  (
    select count(*)
    from public.charges
    where recurring_charge_id = '10000000-0000-4000-8000-000000000003'
  ),
  4::bigint,
  '再実行しても課金履歴は4件のまま'
);

select is(
  (
    select count(*)
    from public.charges
    where recurring_charge_id = '10000000-0000-4000-8000-000000000006'
  ),
  0::bigint,
  '停止中の定期課金は期限がきても履歴が０件'
);

select is(
  (select count(*)
  from public.charges
  where recurring_charge_id = '10000000-0000-4000-8000-000000000007'
  ),
  0::bigint,
  '期限前の定期課金には課金履歴が追加されない'
);

select results_eq(
  $$
    select next_billing_date
    from public.recurring_charges
    where id = '10000000-0000-4000-8000-000000000007'
  $$,
  array[(now() at time zone 'Asia/Tokyo')::date + 2],
  '期限前の定期課金の次回課金日は変わらない'
);


insert into public.recurring_charges (
  id, user_id, app_id, item_name, amount, category,
  billing_cycle, interval_days, billing_day, next_billing_date, status
)
values (
  '10000000-0000-4000-8000-000000000008',
  '10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  '一括処理テスト用の定期課金A',
  500,
  'サブスク',
  'days',
  2,
  null,
  (now() at time zone 'Asia/Tokyo')::date - 6,
  'active'
),
(
  '10000000-0000-4000-8000-000000000009',
  '10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  '一括処理テスト用の定期課金B',
  500,
  'サブスク',
  'days',
  2,
  null,
  (now() at time zone 'Asia/Tokyo')::date - 6,
  'active'
);

select is(
  public.record_due_recurring_charges(),
  8,
  '期限がきた課金履歴を8件追加する'
);

select results_eq(
  $$
    select recurring_charge_id, count(*)
    from public.charges
    where recurring_charge_id in (
      '10000000-0000-4000-8000-000000000008',
      '10000000-0000-4000-8000-000000000009'
    )
    group by recurring_charge_id
    order by recurring_charge_id
  $$,
  $$
    values
      ('10000000-0000-4000-8000-000000000008'::uuid, 4::bigint),
      ('10000000-0000-4000-8000-000000000009'::uuid, 4::bigint)
    order by 1
  $$,
  '一括処理でAとBそれぞれに課金履歴が4件追加される'  
);

insert into public.recurring_charges (
  id, user_id, app_id, item_name, amount, category,
  billing_cycle, interval_days, billing_day, next_billing_date, status
)
values (
  '10000000-0000-4000-8000-000000000013',
  '10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  '毎月31日の定期課金', 500, 'サブスク',
  'monthly', null, 31, date '2026-01-31', 'active'
);

select public.record_due_recurring_charges();

select results_eq(
  $$
    select charged_at
    from public.charges
    where recurring_charge_id = '10000000-0000-4000-8000-000000000013'
      and charged_at < date '2026-04-01'
    order by charged_at  
  $$,
  array[date '2026-01-31',date '2026-02-28', date '2026-03-31'],
  '毎月31日の課金は2月28日に記録され、3月31日に戻る'
);

select is(
  (
    select next_billing_date
    from public.recurring_charges
    where id = '10000000-0000-4000-8000-000000000013'
  ),
  (date_trunc('month', ((now() at time zone 'Asia/Tokyo')::date + 1)::timestamp)
    + interval '1 month')::date - 1,
  '次回課金日は今日より後の最初の月末日になる'  
);

insert into public.recurring_charges (
  id, user_id, app_id, item_name, amount, category,
  billing_cycle, interval_days, billing_day, next_billing_date, status
)
values (
  '10000000-0000-4000-8000-000000000015',
  '10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  '登録済み履歴テスト用の定期課金', 500, 'サブスク',
  'days', 2, null, (now() at time zone 'Asia/Tokyo')::date, 'active'
);

insert into public.charges (
  id, user_id, app_id, recurring_charge_id, item_name, amount, category, charged_at
)
values (
  '10000000-0000-4000-8000-000000000014',
  '10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  '10000000-0000-4000-8000-000000000015',
  '登録済み履歴テスト用の定期課金',
  500,
  'サブスク',
  (now() at time zone 'Asia/Tokyo')::date
);


select public.record_due_recurring_charges();

select is(
( 
  select count(*)
  from public.charges
  where recurring_charge_id =  '10000000-0000-4000-8000-000000000015'
),
1::bigint,
'期限分の履歴がすでにある場合、履歴が追加されない'
);

select results_eq(
  $$
    select next_billing_date
    from  recurring_charges
    where id = '10000000-0000-4000-8000-000000000015'
  $$,
  array[(now() at time zone 'Asia/Tokyo')::date + 2],
  '期限分の履歴がすでにある場合、次回課金日だけ更新される'
);


--認証状態リセット
reset role;


insert into public.recurring_charges (
  id, user_id, app_id, item_name, amount, category,
  billing_cycle, interval_days, billing_day, next_billing_date, status
)
values (
  '10000000-0000-4000-8000-000000000011',
  '10000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000002',
  '他ユーザー除外テスト用の定期課金',
  500,
  'サブスク',
  'days',
  2,
  null,
  (now() at time zone 'Asia/Tokyo')::date,
  'active'
);

set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-4000-8000-000000000010';

select public.record_due_recurring_charges();

--管理者権限に戻し、BのRPC実行でAの課金履歴が追加されていないことを確認する
reset role;

select is(
  (
  select count(*)
  from public.charges
  where recurring_charge_id = '10000000-0000-4000-8000-000000000011'
  ),
  0::bigint,
  '別ユーザーがRPCを呼んでも、所有者の課金履歴は追加されない'
);

select is(
  (
    select next_billing_date
    from public.recurring_charges
    where id = '10000000-0000-4000-8000-000000000011'
  ),
  (now() at time zone 'Asia/Tokyo')::date,
  '別ユーザーがRPCを呼んでも、所有者の次回課金日は変わらない'
);

select * from finish();

rollback;