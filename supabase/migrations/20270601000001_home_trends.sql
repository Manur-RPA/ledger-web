-- PHASE 11. The figures behind the charts on the first page. Worked out here, so a screen never adds up money.
-- Six months of income and costs, on the same rules as the profit and loss, and the bank balance at the end of each of the last 13 weeks.
create function api.home_trends(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare t date := private.uk_today(); m0 date := date_trunc('month', private.uk_today())::date - interval '5 months'; r jsonb;
begin
  perform private.require_user(); perform private.can_read(p_company);
  with ms as (select g::date m from generate_series(m0, date_trunc('month', t), interval '1 month') g),
    pl as (select date_trunc('month', l.journal_date)::date m, coalesce(sum(l.credit - l.debit) filter (where a.type = 'income'), 0)::bigint i, coalesce(sum(l.debit - l.credit) filter (where a.type = 'expense'), 0)::bigint c from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.id = l.account_id where l.company_id = p_company and a.type in ('income', 'expense') and l.journal_date between m0 and t group by 1),
    bl as (select l.journal_date d, sum(l.debit - l.credit)::bigint s from public.journal_lines l join public.accounts a on a.company_id = l.company_id and a.id = l.account_id where l.company_id = p_company and a.is_bank and a.is_active and l.journal_date <= t group by 1),
    ws as (select t - 7 * g d, 12 - g n from generate_series(0, 12) g), bk as (select ws.d, ws.n, coalesce((select sum(s) from bl where bl.d <= ws.d), 0)::bigint b from ws)
  select jsonb_build_object('months', (select jsonb_agg(jsonb_build_object('month', ms.m, 'income', coalesce(pl.i, 0), 'costs', coalesce(pl.c, 0)) order by ms.m) from ms left join pl using (m)),
    'bank', (select jsonb_agg(jsonb_build_object('date', d, 'balance', b) order by d) from bk), 'change', (select max(b) filter (where n = 12) - max(b) filter (where n = 0) from bk)) into r; return r;
end $$;
revoke all on function api.home_trends(uuid) from public, anon, service_role; grant execute on function api.home_trends(uuid) to authenticated;
