create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 name text not null check (char_length(name) between 1 and 100)
);
alter table public.profiles enable row level security;
revoke all on public.profiles from anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
create policy own_profile on public.profiles for all to authenticated
 using ((select auth.uid()) = id) with check ((select auth.uid()) = id);
