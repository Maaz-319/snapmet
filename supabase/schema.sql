-- Run once in a new SnapMeter Supabase project as the project owner.
create table public.readers (
  id uuid primary key references auth.users(id),
  employee_id text not null unique,
  full_name text not null,
  area text not null,
  created_at timestamptz not null default now()
);

create table public.consumers (
  id uuid primary key default gen_random_uuid(),
  consumer_no text not null unique,
  full_name text not null,
  address text not null
);

create table public.meters (
  id uuid primary key default gen_random_uuid(),
  serial_no text not null unique,
  consumer_id uuid not null references public.consumers(id),
  meter_type text not null check (meter_type in ('electricity', 'gas')),
  digit_count integer not null check (digit_count between 4 and 8),
  last_reading numeric not null check (last_reading >= 0),
  last_reading_at timestamptz,
  avg_monthly_units numeric not null check (avg_monthly_units >= 0)
);

create table public.readings (
  id uuid primary key,
  reader_id uuid not null references public.readers(id),
  meter_id uuid references public.meters(id),
  serial_extracted text,
  serial_final text not null check (length(serial_final) between 5 and 25),
  ocr_value text not null check (
    ocr_value ~ '^[0-9]+(\.[0-9]+)?$' and
    length(replace(ocr_value, '.', '')) between 4 and 8
  ),
  final_value text not null check (
    final_value ~ '^[0-9]+(\.[0-9]+)?$' and
    abs(length(replace(final_value, '.', '')) - length(replace(ocr_value, '.', ''))) <= 1
  ),
  previous_value numeric,
  units_consumed numeric,
  confidence_tier text not null check (confidence_tier in ('HIGH', 'MEDIUM')),
  confidence_score integer not null check (
    (confidence_tier = 'HIGH' and confidence_score between 5 and 6) or
    (confidence_tier = 'MEDIUM' and confidence_score between 3 and 4)
  ),
  flags text[] not null default '{}',
  latitude numeric check (latitude between -90 and 90),
  longitude numeric check (longitude between -180 and 180),
  gps_accuracy_m numeric check (gps_accuracy_m >= 0),
  captured_at timestamptz not null,
  received_at timestamptz not null default now(),
  photo_path text not null unique check (photo_path = reader_id::text || '/' || id::text || '.jpg'),
  check ((latitude is null) = (longitude is null)),
  check ((meter_id is null) = (previous_value is null)),
  check ((meter_id is null) = (units_consumed is null)),
  check (units_consumed is null or units_consumed = final_value::numeric - previous_value)
);

create index readings_reader_captured_idx on public.readings (reader_id, captured_at desc);
create index readings_meter_captured_idx on public.readings (meter_id, captured_at desc);

alter table public.readers enable row level security;
alter table public.meters enable row level security;
alter table public.consumers enable row level security;
alter table public.readings enable row level security;

revoke all on public.readers, public.meters, public.consumers, public.readings from anon, authenticated;
grant select on public.readers, public.meters, public.consumers, public.readings to authenticated;
-- The server decides received_at; authenticated clients may not provide it.
grant insert (id, reader_id, meter_id, serial_extracted, serial_final, ocr_value,
  final_value, previous_value, units_consumed, confidence_tier, confidence_score, flags,
  latitude, longitude, gps_accuracy_m, captured_at, photo_path) on public.readings to authenticated;

create policy reader_self on public.readers for select to authenticated
  using (id = (select auth.uid()));
create policy reader_directory_meters on public.meters for select to authenticated
  using (exists (select 1 from public.readers where id = (select auth.uid())));
create policy reader_directory_consumers on public.consumers for select to authenticated
  using (exists (select 1 from public.readers where id = (select auth.uid())));
create policy own_readings on public.readings for select to authenticated
  using (reader_id = (select auth.uid()));
create policy submit_own_readings on public.readings for insert to authenticated with check (
  reader_id = (select auth.uid()) and
  exists (
    select 1 from storage.objects o where o.bucket_id = 'meter-photos' and o.name = photo_path
  ) and
  (meter_id is null or exists (
    select 1 from public.meters m where m.id = meter_id and m.serial_no = serial_final
  ))
);

create view public.meter_directory with (security_invoker = true) as
  select m.id, m.serial_no, m.meter_type, m.digit_count, m.last_reading, m.avg_monthly_units,
    c.consumer_no, c.full_name as name, c.address
  from public.meters m join public.consumers c on m.consumer_id = c.id;
revoke all on public.meter_directory from anon, authenticated;
grant select on public.meter_directory to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('meter-photos', 'meter-photos', false, 350000, array['image/jpeg']);

create policy reader_upload_photo on storage.objects for insert to authenticated with check (
  bucket_id = 'meter-photos' and (storage.foldername(name))[1] = (select auth.uid())::text and
  name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$' and
  exists (select 1 from public.readers where id = (select auth.uid()))
);
create policy reader_view_photo on storage.objects for select to authenticated using (
  bucket_id = 'meter-photos' and (storage.foldername(name))[1] = (select auth.uid())::text
);

create function public.advance_meter_reading()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- Flagged changes remain visible in readings without changing the next field baseline.
  if new.meter_id is not null and not (new.flags && array['abnormal','manually_edited','duplicate']) then
    update public.meters
    set last_reading = new.final_value::numeric, last_reading_at = new.captured_at
    where id = new.meter_id and last_reading <= new.final_value::numeric
      and (last_reading_at is null or new.captured_at > last_reading_at);
  end if;
  return new;
end;
$$;
revoke all on function public.advance_meter_reading() from public, anon, authenticated;
create trigger advance_meter_after_submit after insert on public.readings
  for each row execute function public.advance_meter_reading();
