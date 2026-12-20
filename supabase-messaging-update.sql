-- Autorise le premier message au propriétaire, puis les réponses des deux côtés.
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
