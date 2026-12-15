-- Create the reader accounts in Authentication > Users first, then run this script.
insert into public.readers (id, employee_id, full_name, area)
select u.id, r.employee_id, r.full_name, r.area
from (values
  ('E1001', 'Ali Raza', 'Gulberg North'),
  ('E1002', 'Mariam Khan', 'Gulberg South'),
  ('E1003', 'Bilal Ahmed', 'Canal Road')
) as r(employee_id, full_name, area)
join auth.users u on lower(u.email) = lower(r.employee_id) || '@snapmeter.app'
on conflict (id) do nothing;

insert into public.consumers (consumer_no, full_name, address) values
  ('15 30428 0192014', 'Ayesha Malik', '24 Jasmine Lane, Gulberg'),
  ('15 30428 0192046', 'Hamza Ali', '26 Jasmine Lane, Gulberg'),
  ('25 30428 0562001', 'Sara Iqbal', '11 Park Road, Gulberg')
on conflict (consumer_no) do nothing;

insert into public.meters (serial_no, consumer_id, meter_type, digit_count, last_reading, avg_monthly_units)
select s.serial_no, c.id, s.meter_type, s.digit_count, s.last_reading, s.avg_monthly_units
from (values
  ('LT-0098812', '15 30428 0192014', 'electricity', 5, 12100, 210),
  ('LT-0098825', '15 30428 0192046', 'electricity', 5, 8300, 170),
  ('GS-0087321', '25 30428 0562001', 'gas', 5, 5120, 95)
) as s(serial_no, consumer_no, meter_type, digit_count, last_reading, avg_monthly_units)
join public.consumers c using (consumer_no) on conflict (serial_no) do nothing;
