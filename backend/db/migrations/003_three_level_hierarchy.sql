-- Switch the area hierarchy from District > City > Tehsil > Village (levels 0-3)
-- to District > Tehsil > Village (levels 0-2), converting data that already exists.
--
-- Existing data can be in either of two shapes:
--   a) seeded/real 4-level data: District > City > Tehsil > Village
--      -> each City that holds Tehsils is dissolved; its Tehsils move up under the District.
--   b) data added from the old app, where an admin added "tehsils" under a district
--      (stored as level 1) and "villages" under them (stored as level 2)
--      -> the numbers already match the new meaning and stay as they are.
-- Same-name siblings that meet after a move are merged (children, contacts, complaints… all re-pointed).

drop trigger if exists areas_ancestors_trg on areas;
alter table areas drop constraint if exists areas_level_check;

-- Re-point every reference from one area to another, merge children with the same name, delete the source.
create or replace function pg_temp.merge_area(src bigint, dst bigint) returns void language plpgsql as $$
declare k record; twin bigint;
begin
  for k in select id, name from areas where parent_id = src loop
    select id into twin from areas where parent_id = dst and lower(name) = lower(k.name) and id <> k.id;
    if twin is null then
      update areas set parent_id = dst where id = k.id;
    else
      perform pg_temp.merge_area(k.id, twin);
    end if;
  end loop;
  update users set scope_area_id = dst where scope_area_id = src;
  update contacts set village_id = dst where village_id = src;
  update authorities set area_id = dst where area_id = src;
  update complaints set village_id = dst where village_id = src;
  update tasks set village_id = dst where village_id = src;
  update development_works set village_id = dst where village_id = src;
  update events set village_id = dst where village_id = src;
  update activity_log set area_id = dst where area_id = src;
  update areas set meta = (select a.meta from areas a where a.id = src) || meta where id = dst;
  delete from areas where id = src;
end $$;

do $$
declare c record; t record; twin bigint;
begin
  -- Cities that really contain tehsils (a child that has children of its own).
  for c in
    select a.id, a.parent_id from areas a
     where a.level = 1
       and exists (select 1 from areas k where k.parent_id = a.id and exists (select 1 from areas g where g.parent_id = k.id))
  loop
    update areas set name = name || ' ~' || id where id = c.id;   -- frees the name (city and tehsil are often namesakes)
    for t in select id, name from areas where parent_id = c.id loop
      select id into twin from areas where parent_id = c.parent_id and lower(name) = lower(t.name) and id <> t.id;
      if twin is null then
        update areas set parent_id = c.parent_id, level = 1 where id = t.id;
      else
        perform pg_temp.merge_area(t.id, twin);
      end if;
    end loop;
    perform pg_temp.merge_area(c.id, c.parent_id);  -- users/authorities scoped to the city now point at the district
  end loop;

  -- Remaining depth fix-ups: whatever sits two levels below a district is a village.
  update areas set level = 2 where level = 3;
  update areas a set level = 1 from areas p where a.parent_id = p.id and p.level = 0 and a.level <> 1;
  update areas a set level = 2 from areas p where a.parent_id = p.id and p.level = 1 and a.level <> 2;
end $$;

-- Anything still deeper than a village (should not happen) is re-parented to its tehsil.
update areas a set parent_id = p.parent_id
  from areas p where a.parent_id = p.id and p.level = 2;

-- Rebuild ancestor paths for the whole tree.
with recursive t as (
  select id, array[id]::bigint[] as anc from areas where parent_id is null
  union all
  select a.id, t.anc || a.id from areas a join t on a.parent_id = t.id
)
update areas set ancestors = t.anc from t where areas.id = t.id;

alter table areas add constraint areas_level_check check (level between 0 and 2);

-- District (0) > Tehsil (1) > Village (2). The level always follows the parent.
create or replace function areas_set_ancestors() returns trigger language plpgsql as $$
declare p record;
begin
  if new.parent_id is null then
    new.level := 0;
    new.ancestors := array[new.id];
  else
    select level, ancestors into p from areas where id = new.parent_id;
    if p.level >= 2 then raise exception 'villages cannot contain other areas'; end if;
    new.level := p.level + 1;
    new.ancestors := p.ancestors || new.id;
  end if;
  return new;
end $$;
create trigger areas_ancestors_trg before insert or update of parent_id on areas
  for each row execute function areas_set_ancestors();

-- Tehsil / village lists are read a lot.
create index if not exists areas_parent_idx on areas (parent_id);
