-- YOUFIND : base de données et règles de sécurité
-- À coller dans Supabase > SQL Editor > New query, puis Run.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.items (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  code text not null unique check (code ~ '^[0-9]{8}$'),
  label text not null check (char_length(label) between 1 and 80),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.items(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now(),
  constraint different_participants check (sender_id <> recipient_id)
);

create index if not exists items_code_idx on public.items(code);
create index if not exists messages_item_created_idx on public.messages(item_id, created_at);
create index if not exists messages_recipient_idx on public.messages(recipient_id, created_at);

-- Crée automatiquement le profil à l'inscription.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''), 'Utilisateur YOUFIND')
  );
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- Vérifie qu'un message concerne bien le propriétaire de l'objet,
-- ou qu'il s'agit d'une réponse à une conversation déjà commencée.
create or replace function public.youfind_can_send_message(
  p_item_id uuid,
  p_sender_id uuid,
  p_recipient_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.items i
    where i.id = p_item_id
      and i.active = true
      and (
        (i.owner_id = p_recipient_id and i.owner_id <> p_sender_id)
        or
        (
          i.owner_id = p_sender_id
          and exists (
            select 1
            from public.messages m
            where m.item_id = p_item_id
              and m.sender_id = p_recipient_id
              and m.recipient_id = p_sender_id
          )
        )
      )
  );
$$;

alter table public.profiles enable row level security;
alter table public.items enable row level security;
alter table public.messages enable row level security;

drop policy if exists "Profiles visible to signed-in users" on public.profiles;
create policy "Profiles visible to signed-in users"
  on public.profiles for select to authenticated
  using (true);

drop policy if exists "Users update own profile" on public.profiles;
create policy "Users update own profile"
  on public.profiles for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

drop policy if exists "Active items are publicly searchable" on public.items;
create policy "Active items are publicly searchable"
  on public.items for select to anon, authenticated
  using (active = true);

drop policy if exists "Users create own items" on public.items;
create policy "Users create own items"
  on public.items for insert to authenticated
  with check (owner_id = (select auth.uid()));

drop policy if exists "Owners update own items" on public.items;
create policy "Owners update own items"
  on public.items for update to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

drop policy if exists "Owners delete own items" on public.items;
create policy "Owners delete own items"
  on public.items for delete to authenticated
  using (owner_id = (select auth.uid()));

drop policy if exists "Participants read their messages" on public.messages;
create policy "Participants read their messages"
  on public.messages for select to authenticated
  using (
    sender_id = (select auth.uid())
    or recipient_id = (select auth.uid())
  );

drop policy if exists "Participants send valid messages" on public.messages;
create policy "Participants send valid messages"
  on public.messages for insert to authenticated
  with check (
    sender_id = (select auth.uid())
    and public.youfind_can_send_message(item_id, sender_id, recipient_id)
  );

grant usage on schema public to anon, authenticated;
grant select on public.items to anon, authenticated;
grant select, insert, update, delete on public.items to authenticated;
grant select, update on public.profiles to authenticated;
grant select, insert on public.messages to authenticated;
