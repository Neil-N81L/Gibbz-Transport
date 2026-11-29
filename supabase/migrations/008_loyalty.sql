-- Loyalty reward: every 11th trip a customer takes is 10% off (one seat), then the count starts again.
-- A trip is one journey (date + direction) on a confirmed booking under the customer's cell number.
-- Cancelled bookings don't count. Staff cancel no-shows so they drop out too.
alter table bookings add column if not exists loyalty boolean not null default false;

create or replace function norm_phone(p text) returns text language sql immutable set search_path = public as $$
  select case when d like '264%' then '0' || substr(d, 4) else d end
  from (select regexp_replace(coalesce(p, ''), '\D', '', 'g') as d) x
$$;

-- trips: confirmed journeys so far (travelled + booked ahead); travelled: journeys already past.
-- position = trips mod 11: the next booking gets the discount when position = 10.
create or replace function loyalty_status(p_phone text)
returns json language plpgsql stable security definer set search_path = public as $$
declare t int; done int; today date := (now() at time zone 'Africa/Windhoek')::date;
begin
  if not (coalesce(auth.role(), '') = 'service_role' or is_staff()) then raise exception 'not allowed'; end if;
  if length(norm_phone(p_phone)) < 9 then return json_build_object('trips', 0, 'travelled', 0, 'position', 0, 'due', false); end if;
  select count(distinct (trip_date, dir)), count(distinct (trip_date, dir)) filter (where trip_date < today)
    into t, done from bookings where status = 'confirmed' and norm_phone(phone) = norm_phone(p_phone);
  return json_build_object('trips', t, 'travelled', done, 'position', t % 11, 'due', t % 11 = 10);
end $$;
revoke all on function loyalty_status(text) from public, anon;
grant execute on function loyalty_status(text) to authenticated, service_role;
