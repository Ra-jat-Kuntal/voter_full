-- Voter CRM schema. Plain PostgreSQL 15+ (works on Supabase, Neon, RDS, local).
create extension if not exists pg_trgm;

-- ---------------------------------------------------------------- areas
-- District (0) > City (1) > Tehsil (2) > Village (3)
create table areas (
  id          bigserial primary key,
  parent_id   bigint references areas(id) on delete restrict,
  level       smallint not null check (level between 0 and 3),
  name        text not null,
  name_hi     text,
  ancestors   bigint[] not null default '{}',   -- ids from root to self (inclusive)
  meta        jsonb not null default '{}',      -- village profile: population, pradhan, pincode, notes
  created_at  timestamptz not null default now()
);
create unique index areas_parent_name_uq on areas (coalesce(parent_id, 0), lower(name));
create index areas_ancestors_gin on areas using gin (ancestors);
create index areas_level_idx on areas (level);

create or replace function areas_set_ancestors() returns trigger language plpgsql as $$
begin
  if new.parent_id is null then
    if new.level <> 0 then raise exception 'only districts can have no parent'; end if;
    new.ancestors := array[new.id];
  else
    select ancestors || new.id into new.ancestors from areas where id = new.parent_id;
    if (select level from areas where id = new.parent_id) <> new.level - 1 then
      raise exception 'area level must be parent level + 1';
    end if;
  end if;
  return new;
end $$;
create trigger areas_ancestors_trg before insert or update of parent_id on areas
  for each row execute function areas_set_ancestors();

-- ---------------------------------------------------------------- users
create type user_role as enum ('super_admin', 'admin', 'employee');

create table users (
  id             bigserial primary key,
  name           text not null,
  email          text unique,
  phone          text unique,
  password_hash  text not null,
  role           user_role not null,
  scope_area_id  bigint references areas(id),     -- null only for super_admin
  can_export     boolean not null default false,
  active         boolean not null default true,
  lang           text not null default 'en' check (lang in ('en','hi')),
  created_by     bigint references users(id),
  created_at     timestamptz not null default now(),
  check (email is not null or phone is not null),
  check (role = 'super_admin' or scope_area_id is not null)
);

-- ---------------------------------------------------------------- contacts
create type contact_status as enum ('active', 'shifted', 'deceased');

create table contacts (
  id               bigserial primary key,
  village_id       bigint not null references areas(id),
  name             text not null,
  father_name      text,
  gender           char(1) check (gender in ('M','F','O')),
  dob              date,
  age_years        smallint check (age_years between 0 and 130), -- used when dob unknown
  age_recorded_on  date,
  anniversary      date,
  mobile           text check (mobile ~ '^[6-9][0-9]{9}$'),
  alt_mobile       text,
  address          text,
  booth_no         integer,
  voter_list_no    text,
  status           contact_status not null default 'active',
  tags             text[] not null default '{}',
  notes            text,
  birth_md         smallint generated always as ((extract(month from dob) * 100 + extract(day from dob))::smallint) stored,
  anniv_md         smallint generated always as ((extract(month from anniversary) * 100 + extract(day from anniversary))::smallint) stored,
  created_by       bigint references users(id),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create index contacts_village_idx on contacts (village_id);
create index contacts_mobile_idx on contacts (mobile);
create index contacts_name_trgm on contacts using gin (name gin_trgm_ops);
create unique index contacts_voter_no_uq on contacts (voter_list_no) where voter_list_no is not null;
create index contacts_birth_md_idx on contacts (birth_md) where birth_md is not null;
create index contacts_anniv_md_idx on contacts (anniv_md) where anniv_md is not null;
create index contacts_created_by_idx on contacts (created_by);

create or replace function contact_age(c contacts) returns int language sql stable as $$
  select case
    when c.dob is not null then extract(year from age(c.dob))::int
    when c.age_years is not null then c.age_years + extract(year from age(coalesce(c.age_recorded_on, c.created_at::date)))::int
  end
$$;

create table saved_filters (
  id          bigserial primary key,
  user_id     bigint not null references users(id) on delete cascade,
  name        text not null,
  filter      jsonb not null,
  shared      boolean not null default false,
  created_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------- government directory
create table authorities (
  id           bigserial primary key,
  designation  text not null,           -- CM, DM, SDM, SSP, SP, CEO, Other
  name         text not null,
  department   text,
  area_id      bigint references areas(id),
  phone        text,
  email        text,
  office       text,
  verified     boolean not null default false,
  created_at   timestamptz not null default now()
);

-- ---------------------------------------------------------------- complaints
create type complaint_status as enum ('open', 'in_progress', 'resolved', 'closed');

create table complaints (
  id                 bigserial primary key,
  ref_no             text unique,
  contact_id         bigint references contacts(id) on delete set null,
  village_id         bigint not null references areas(id),
  title              text not null,
  description        text,
  category           text,
  department         text,
  authority_id       bigint references authorities(id),
  assigned_to        bigint references users(id),
  status             complaint_status not null default 'open',
  priority           smallint not null default 2 check (priority between 1 and 3), -- 1 high
  due_date           date,
  next_follow_up_at  timestamptz,
  escalation_level   smallint not null default 0,
  resolution_notes   text,
  resolved_at        timestamptz,
  created_by         bigint references users(id),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);
create index complaints_assigned_idx on complaints (assigned_to, status);
create index complaints_village_idx on complaints (village_id);
create index complaints_contact_idx on complaints (contact_id);
create index complaints_followup_idx on complaints (next_follow_up_at) where status in ('open','in_progress');

create table complaint_updates (
  id            bigserial primary key,
  complaint_id  bigint not null references complaints(id) on delete cascade,
  user_id       bigint references users(id),
  kind          text not null check (kind in ('note','follow_up','status','assign','escalate')),
  body          text,
  from_status   complaint_status,
  to_status     complaint_status,
  created_at    timestamptz not null default now()
);
create index complaint_updates_c_idx on complaint_updates (complaint_id, created_at);
create index complaint_updates_user_idx on complaint_updates (user_id, created_at);

-- ---------------------------------------------------------------- tasks
create type task_status as enum ('pending', 'in_progress', 'done');

create table tasks (
  id            bigserial primary key,
  title         text not null,
  description   text,
  assigned_to   bigint not null references users(id),
  created_by    bigint references users(id),
  complaint_id  bigint references complaints(id) on delete cascade,
  contact_id    bigint references contacts(id) on delete set null,
  village_id    bigint references areas(id),
  due_at        timestamptz,
  status        task_status not null default 'pending',
  completed_at  timestamptz,
  delay_reason  text,
  created_at    timestamptz not null default now()
);
create index tasks_assigned_idx on tasks (assigned_to, status, due_at);

-- ---------------------------------------------------------------- calls
create table calls (
  id            bigserial primary key,
  contact_id    bigint not null references contacts(id) on delete cascade,
  user_id       bigint not null references users(id),
  complaint_id  bigint references complaints(id) on delete set null,
  direction     text not null default 'outgoing' check (direction in ('outgoing','incoming')),
  started_at    timestamptz not null default now(),
  duration_sec  integer not null default 0,
  outcome       text not null check (outcome in ('connected','no_answer','busy','switched_off','wrong_number','callback')),
  notes         text,
  follow_up_at  timestamptz
);
create index calls_contact_idx on calls (contact_id, started_at desc);
create index calls_user_idx on calls (user_id, started_at desc);

-- ---------------------------------------------------------------- development works
create type work_status as enum ('proposed', 'ongoing', 'completed');

create table development_works (
  id           bigserial primary key,
  village_id   bigint not null references areas(id),
  title        text not null,
  description  text,
  status       work_status not null default 'proposed',
  department   text,
  budget       numeric(14,2),
  start_date   date,
  end_date     date,
  photos       text[] not null default '{}',
  created_by   bigint references users(id),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create index dev_works_village_idx on development_works (village_id, status);

-- ---------------------------------------------------------------- events & meetings
create table events (
  id           bigserial primary key,
  village_id   bigint references areas(id),
  kind         text not null default 'meeting' check (kind in ('meeting','event')),
  title        text not null,
  description  text,
  starts_at    timestamptz not null,
  location     text,
  minutes      text,
  created_by   bigint references users(id),
  created_at   timestamptz not null default now()
);
create index events_village_idx on events (village_id, starts_at desc);
create index events_starts_idx on events (starts_at);

create table event_participants (
  event_id    bigint not null references events(id) on delete cascade,
  contact_id  bigint not null references contacts(id) on delete cascade,
  attended    boolean not null default false,
  primary key (event_id, contact_id)
);

-- ---------------------------------------------------------------- notifications & audit
create table notifications (
  id          bigserial primary key,
  user_id     bigint not null references users(id) on delete cascade,
  kind        text not null,
  title       text not null,
  body        text,
  link        text,
  dedupe_key  text,
  read_at     timestamptz,
  whatsapp_sent_at timestamptz,
  created_at  timestamptz not null default now()
);
create unique index notifications_dedupe_uq on notifications (user_id, dedupe_key) where dedupe_key is not null;
create index notifications_user_idx on notifications (user_id, created_at desc);

create table activity_log (
  id          bigserial primary key,
  user_id     bigint references users(id) on delete set null,
  action      text not null,
  entity      text,
  entity_id   bigint,
  area_id     bigint references areas(id) on delete set null,
  meta        jsonb not null default '{}',
  created_at  timestamptz not null default now()
);
create index activity_log_created_idx on activity_log (created_at desc);
