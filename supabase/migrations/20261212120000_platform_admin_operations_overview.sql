begin;

-- The principal FIA&CO administrator may monitor real company operations
-- across participants, but receives only a deliberately limited projection.
-- No prices, margins, cost lines, quotes, incident descriptions or audit payloads.
create or replace function private.can_view_platform_operations()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select (select auth.uid()) is not null
     and exists (
       select 1
       from auth.users u
       where u.id=(select auth.uid())
         and u.email_confirmed_at is not null
     )
     and (
       private.is_platform_ceo()
       or exists (
         select 1
         from private.platform_team_memberships m
         where m.user_id=(select auth.uid())
           and m.role='principal_administrator'
           and m.status='active'
       )
     );
$function$;

revoke all on function private.can_view_platform_operations()
  from public,anon,authenticated;

create or replace function public.list_platform_operations_overview()
returns table (
  operation_id uuid,
  reference text,
  title text,
  status text,
  operation_type text,
  updated_at timestamptz,
  participants jsonb,
  delivery_confirmed_at timestamptz,
  buyer_receipt_confirmed_at timestamptz,
  open_incident_count integer,
  resolved_incident_count integer,
  blocking_incident_count integer
)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.can_view_platform_operations() then
    raise exception 'PLATFORM_OPERATIONS_VIEW_REQUIRED'
      using errcode='42501';
  end if;

  return query
  select o.id,
         o.reference,
         o.title,
         o.status,
         o.operation_type,
         o.updated_at,
         coalesce((
           select jsonb_agg(
             jsonb_build_object(
               'role',op.participant_role,
               'company',org.name,
               'status',op.status
             )
             order by op.participant_role
           )
           from public.operation_participants op
           join public.organizations org on org.id=op.organization_id
           where op.operation_id=o.id
         ),'[]'::jsonb),
         (
           select max(c.confirmed_at)
           from public.operation_confirmations c
           where c.operation_id=o.id
             and c.participant_role='carrier'
             and c.confirmation_type='delivery'
         ),
         (
           select max(c.confirmed_at)
           from public.operation_confirmations c
           where c.operation_id=o.id
             and c.participant_role='buyer'
             and c.confirmation_type='receipt'
         ),
         (
           select count(*)::integer
           from public.operation_incidents i
           where i.operation_id=o.id and i.status='open'
         ),
         (
           select count(*)::integer
           from public.operation_incidents i
           where i.operation_id=o.id and i.status='resolved'
         ),
         (
           select count(*)::integer
           from public.operation_incidents i
           where i.operation_id=o.id and i.status='open'
             and i.blocks_progress
         )
  from public.operations o
  where coalesce(o.is_synthetic,false)=false
    and exists (
      select 1 from public.operation_participants op
      where op.operation_id=o.id
    )
  order by o.updated_at desc,o.id;
end;
$function$;

revoke all on function public.list_platform_operations_overview()
  from public,anon;
grant execute on function public.list_platform_operations_overview()
  to authenticated;

commit;
