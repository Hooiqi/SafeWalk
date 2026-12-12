-- Supervisor-requested change after the demo (docs/PLAN.md A27).
--
-- 1. A pending report is visible to every signed-in user at once as an
--    "unconfirmed" incident (category, severity, time and count only; the
--    reporter's description stays private), until 24 hours after the latest
--    matching report.
-- 2. If security has not reviewed it by then, it is closed as EXPIRED and leaves
--    the map. Staff can still verify or reject it later.
-- 3. Security has a review target per severity, counted from the first report:
--    HIGH 15 minutes, MEDIUM 1 hour, LOW 4 hours (incident_review_due below).
--
-- The same numbers live in packages/shared (UNCONFIRMED_VISIBLE_HOURS,
-- REVIEW_TARGET_MINUTES); the server uses those and its own clock.

alter type public.incident_status add value if not exists 'EXPIRED';

alter table public.incident_group
  add column expired_at timestamptz;   -- when it left the map without a review

-- Review deadline for an incident: first report + target for its severity.
create or replace function public.incident_review_due(first_reported timestamptz, severity public.incident_severity)
returns timestamptz
language sql immutable
as $$
  select first_reported + case severity
                            when 'HIGH' then interval '15 minutes'
                            when 'MEDIUM' then interval '1 hour'
                            else interval '4 hours'
                          end
$$;

create index incident_group_pending_idx on public.incident_group (last_reported_at)
  where status = 'PENDING';

-- Row Level Security: students may now also read pending incidents that are
-- still within their 24-hour window. incident_group holds no reporter,
-- description or photo (those are in incident_report, still own-or-staff only).
drop policy incident_group_select_verified on public.incident_group;
create policy incident_group_select_visible on public.incident_group
  for select to authenticated
  using (
    status = 'VERIFIED'
    or (status = 'PENDING' and last_reported_at > now() - interval '24 hours')
    or public.is_security_staff(auth.uid())
  );
