create table public.preferences (
 id uuid primary key references auth.users(id) on delete cascade,
 settings jsonb not null default '{}'::jsonb
 check(jsonb_typeof(settings)='object' and octet_length(settings::text)<=4096)
);
alter table public.preferences enable row level security;
revoke all on public.preferences from public,anon,authenticated;
grant select,insert,update,delete on public.preferences to authenticated;
create policy owner_preferences on public.preferences for all to authenticated
using ((select auth.uid())=id) with check ((select auth.uid())=id);
