-- Chat publik WAREHOUSE PT ABDI PUTRA PRATAMA
-- Jalankan ulang seluruh isi file ini di Supabase > SQL Editor setelah pembaruan.
-- Semua pengunjung website dapat membaca dan mengirim pesan dengan nama tampilan.

create table if not exists public.warehouse_chat_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid references auth.users(id) on delete set null,
  sender_name text not null default 'Pengguna',
  sender_plant text,
  message text not null check (char_length(btrim(message)) between 1 and 2000),
  created_at timestamptz not null default now()
);

-- Migrasi dari versi chat sebelumnya yang hanya mengizinkan operator login.
alter table public.warehouse_chat_messages
  alter column sender_id drop not null;

alter table public.warehouse_chat_messages
  alter column sender_name set default 'Pengguna';

alter table public.warehouse_chat_messages
  drop constraint if exists warehouse_chat_messages_sender_name_length_check;

alter table public.warehouse_chat_messages
  add constraint warehouse_chat_messages_sender_name_length_check
  check (char_length(btrim(sender_name)) between 2 and 60);

create index if not exists warehouse_chat_messages_created_at_idx
  on public.warehouse_chat_messages (created_at desc);

alter table public.warehouse_chat_messages enable row level security;

-- Nama tampilan berasal dari isian pengguna. Identitas akun tetap dicatat
-- apabila pengirim sedang login; pengunjung tanpa login dicatat sebagai guest.
create or replace function public.warehouse_chat_prepare_message()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  profile_plant text;
begin
  new.message := btrim(coalesce(new.message, ''));
  new.sender_name := btrim(coalesce(new.sender_name, ''));

  if char_length(new.message) < 1 or char_length(new.message) > 2000 then
    raise exception 'CHAT_MESSAGE_LENGTH_INVALID';
  end if;

  if char_length(new.sender_name) < 2 or char_length(new.sender_name) > 60 then
    raise exception 'CHAT_DISPLAY_NAME_LENGTH_INVALID';
  end if;

  if auth.uid() is not null then
    select p.plant
      into profile_plant
    from public.warehouse_operator_profiles p
    where p.id = auth.uid();

    new.sender_id := auth.uid();
    new.sender_plant := coalesce(profile_plant, nullif(btrim(new.sender_plant), ''));
  else
    new.sender_id := null;
    new.sender_plant := null;
  end if;

  new.created_at := coalesce(new.created_at, now());
  return new;
end;
$function$;

drop trigger if exists warehouse_chat_prepare_message_trigger
  on public.warehouse_chat_messages;

create trigger warehouse_chat_prepare_message_trigger
before insert on public.warehouse_chat_messages
for each row execute function public.warehouse_chat_prepare_message();

-- Hapus kebijakan lama dan pasang akses chat untuk guest serta akun login.
drop policy if exists "Approved operators can read warehouse chat"
  on public.warehouse_chat_messages;
drop policy if exists "Approved operators can send warehouse chat"
  on public.warehouse_chat_messages;
drop policy if exists "Public visitors can read warehouse chat"
  on public.warehouse_chat_messages;
drop policy if exists "Public visitors can send warehouse chat"
  on public.warehouse_chat_messages;

create policy "Public visitors can read warehouse chat"
on public.warehouse_chat_messages
for select
to anon, authenticated
using (true);

create policy "Public visitors can send warehouse chat"
on public.warehouse_chat_messages
for insert
to anon, authenticated
with check (
  (auth.uid() is null and sender_id is null)
  or (auth.uid() is not null and sender_id = auth.uid())
);

grant select, insert on public.warehouse_chat_messages to anon, authenticated;

-- Aktifkan Realtime untuk chat jika publication Supabase tersedia.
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
