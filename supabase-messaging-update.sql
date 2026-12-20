-- YOUFIND : mise à jour pour les photos dans la messagerie
-- À coller dans Supabase > SQL Editor > New query, puis Run.

-- Ajoute le champ qui stocke l'adresse de la photo associée à un message.
alter table public.messages
  add column if not exists photo_url text;

-- Crée le stockage des photos de conversation (images de 5 Mo maximum).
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

-- Un utilisateur connecté ne peut déposer des images que dans son propre dossier.
drop policy if exists "YOUFIND users upload own message photos" on storage.objects;
create policy "YOUFIND users upload own message photos"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'message-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

-- Un utilisateur peut supprimer uniquement les images de son propre dossier.
drop policy if exists "YOUFIND users delete own message photos" on storage.objects;
create policy "YOUFIND users delete own message photos"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'message-photos'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);
