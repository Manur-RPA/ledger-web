-- A repeated request returns the first result instead of acting twice.
create table private.idempotency_records (
  user_id uuid not null,
  key uuid not null,
  action text not null,
  request_hash bytea not null,
  response jsonb,
  created_at timestamptz not null default now(),
  primary key (user_id, key)
);

-- Returns null for a new request, or {"response": ...} for a repeat.
-- A second copy that arrives while the first is running waits here until the first finishes.
create function private.begin_request(p_key uuid, p_action text, p_request jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare h bytea := sha256(convert_to(p_action || p_request::text, 'UTF8')); r private.idempotency_records;
begin
  if p_key is null then perform private.fail('invalid_input', 'The request is missing its reference. Reload the page and try again.'); end if;
  perform set_config('app.action', p_action, true), set_config('app.request_id', p_key::text, true), set_config('app.reason', '', true);
  insert into private.idempotency_records (user_id, key, action, request_hash) values (auth.uid(), p_key, p_action, h) on conflict do nothing;
  if found then return null; end if;
  select * into r from private.idempotency_records where user_id = auth.uid() and key = p_key;
  if r.request_hash is distinct from h then perform private.fail('request_reused', 'This form was already sent with different details. Reload the page and try again.'); end if;
  return jsonb_build_object('response', r.response);
end $$;

create function private.finish_request(p_key uuid, p_response jsonb) returns void
language sql security definer set search_path = '' as $$
  update private.idempotency_records set response = p_response where user_id = auth.uid() and key = p_key;
$$;
