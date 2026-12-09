-- Chat bersama operator WAREHOUSE PT ABDI PUTRA PRATAMA
-- Jalankan sekali melalui Supabase Dashboard > SQL Editor > New query.

create table if not exists public.warehouse_chat_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users(id) on delete cascade,
  sender_name text not null default 'Operator Warehouse',
  sender_plant text,
  message text not null check (char_length(btrim(message)) between 1 and 2000),
  created_at timestamptz not null default now()
);

create index if not exists warehouse_chat_messages_created_at_idx
  on public.warehouse_chat_messages (created_at desc);

alter table public.warehouse_chat_messages enable row level security;

create or replace function public.warehouse_chat_is_approved_operator()
returns boolean
language sql
stable
security definer
set search_path = public
as $function$
  select exists (
    select 1
    from public.warehouse_operator_profiles p
    where p.id = auth.uid()
      and p.approval_status = 'approved'
  );
$function$;

revoke all on function public.warehouse_chat_is_approved_operator() from public;
grant execute on function public.warehouse_chat_is_approved_operator() to authenticated;

create or replace function public.warehouse_chat_prepare_message()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  profile_name text;
  profile_plant text;
begin
  if auth.uid() is null then
    raise exception 'AUTHENTICATED_OPERATOR_REQUIRED';
  end if;

  select
    coalesce(nullif(btrim(p.full_name), ''), nullif(btrim(p.email), ''), 'Operator Warehouse'),
    p.plant
  into profile_name, profile_plant
  from public.warehouse_operator_profiles p
  where p.id = auth.uid()
    and p.approval_status = 'approved';

  if not found then
    raise exception 'APPROVED_OPERATOR_REQUIRED';
  end if;

  new.sender_id := auth.uid();
  new.sender_name := profile_name;
  new.sender_plant := profile_plant;
  new.created_at := coalesce(new.created_at, now());
  new.message := btrim(new.message);

  return new;
end;
$function$;

drop trigger if exists warehouse_chat_prepare_message_trigger
  on public.warehouse_chat_messages;

create trigger warehouse_chat_prepare_message_trigger
before insert on public.warehouse_chat_messages
for each row execute function public.warehouse_chat_prepare_message();

drop policy if exists "Approved operators can read warehouse chat"
  on public.warehouse_chat_messages;

create policy "Approved operators can read warehouse chat"
on public.warehouse_chat_messages
for select
to authenticated
using (public.warehouse_chat_is_approved_operator());

drop policy if exists "Approved operators can send warehouse chat"
  on public.warehouse_chat_messages;

create policy "Approved operators can send warehouse chat"
on public.warehouse_chat_messages
for insert
to authenticated
with check (
  sender_id = auth.uid()
  and public.warehouse_chat_is_approved_operator()
);

grant select, insert on public.warehouse_chat_messages to authenticated;

-- Aktifkan perubahan realtime untuk tabel chat jika publication Supabase tersedia.
do $block$
begin
  if exists (
    select 1 from pg_publication where pubname = 'supabase_realtime'
  ) and not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'warehouse_chat_messages'
  ) then
    execute 'alter publication supabase_realtime add table public.warehouse_chat_messages';
  end if;
end;
$block$;
