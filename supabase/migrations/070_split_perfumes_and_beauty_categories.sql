-- Split "عطور وتجميل" into two separate top-level departments:
--   1) "عطور" (Perfumes) — promoted from existing 'عطور' category so all
--      existing perfume products keep their category_id intact.
--   2) "تجميل" (Beauty) — renamed from 'عطور وتجميل' so existing beauty
--      subcategories (مكياج، عناية بالبشرة، عناية بالشعر) stay attached.
begin;

-- 1) Promote existing 'عطور' to a top-level department (or create if missing)
insert into public.categories (name, name_en, icon_key, sort_order, is_active, parent_id)
values ('عطور', 'Perfumes', 'perfumes', 60, true, null)
on conflict (name) do update set
  name_en = 'Perfumes',
  icon_key = 'perfumes',
  sort_order = 60,
  is_active = true,
  parent_id = null;

-- 2) Rename 'عطور وتجميل' to 'تجميل' (keeping its UUID & children intact)
do $$
declare
  v_old_id uuid;
  v_beauty_id uuid;
begin
  select id into v_old_id from public.categories where name = 'عطور وتجميل' limit 1;
  select id into v_beauty_id from public.categories where name = 'تجميل' limit 1;

  if v_old_id is not null and v_beauty_id is null then
    update public.categories
       set name = 'تجميل',
           name_en = 'Beauty',
           icon_key = 'beauty',
           sort_order = 70,
           is_active = true,
           parent_id = null
     where id = v_old_id;
  elsif v_beauty_id is not null then
    update public.categories
       set name_en = 'Beauty',
           icon_key = 'beauty',
           sort_order = 70,
           is_active = true,
           parent_id = null
     where id = v_beauty_id;
    if v_old_id is not null and v_old_id <> v_beauty_id then
      update public.categories set parent_id = v_beauty_id where parent_id = v_old_id;
      update public.products set category_id = v_beauty_id where category_id = v_old_id;
      delete from public.categories where id = v_old_id;
    end if;
  else
    insert into public.categories (name, name_en, icon_key, sort_order, is_active, parent_id)
    values ('تجميل', 'Beauty', 'beauty', 70, true, null);
  end if;
end;
$$;

-- 3) Add useful subcategories under 'عطور' (Perfumes)
with perfume_subs(name, name_en, pos) as (
  values
    ('عطور رجالية', 'Men Perfumes', 10),
    ('عطور نسائية', 'Women Perfumes', 20),
    ('عطور شرقية وعود', 'Oriental & Oud', 30),
    ('معطرات جسم', 'Body Mists', 40)
)
insert into public.categories (name, name_en, parent_id, sort_order, is_active)
select s.name, s.name_en, p.id, s.pos, true
  from perfume_subs s
  join public.categories p on p.name = 'عطور' and p.parent_id is null
on conflict (name) do update set
  name_en = coalesce(nullif(trim(public.categories.name_en), ''), excluded.name_en),
  parent_id = excluded.parent_id,
  sort_order = excluded.sort_order,
  is_active = true;

notify pgrst, 'reload schema';
commit;
