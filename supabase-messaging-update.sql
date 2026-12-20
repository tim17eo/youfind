-- YOUFIND : activer les photos dans la messagerie et les réponses.
-- À exécuter dans Supabase > SQL Editor > New query > Run.

-- 1. Ajoute la colonne utilisée par le site pour enregistrer la photo jointe.
alter table public.messages
  add column if not exists photo_url text;

-- 2. Crée le stockage public des images de conversation (5 Mo maximum).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'message-photos',
  'message-photos',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/gif']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- 3. Chaque utilisateur connecté peut déposer des images dans son propre dossier.
drop policy if exists "YOUFIND users upload own message photos" on storage.objects;
create policy "YOUFIND users upload own message photos"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'message-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

drop policy if exists "YOUFIND users delete own message photos" on storage.objects;
create policy "YOUFIND users delete own message photos"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'message-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

-- 4. Autorise le premier message au propriétaire, puis les réponses dans cette conversation.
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
      and p_sender_id <> p_recipient_id
      and (
        (i.owner_id = p_recipient_id and i.owner_id <> p_sender_id)
        or
        (
          (i.owner_id = p_sender_id or i.owner_id = p_recipient_id)
          and exists (
            select 1
            from public.messages m
            where m.item_id = p_item_id
              and (
                (m.sender_id = p_sender_id and m.recipient_id = p_recipient_id)
                or
                (m.sender_id = p_recipient_id and m.recipient_id = p_sender_id)
              )
          )
        )
      )
  );
$$;
