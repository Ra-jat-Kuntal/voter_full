create table job_runs (
  name    text not null,
  run_on  date not null,
  ran_at  timestamptz not null default now(),
  result  jsonb,
  primary key (name, run_on)
);
alter table event_participants add column reminded_at timestamptz;
