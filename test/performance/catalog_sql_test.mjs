// npm/pnpm install --prefix build/catalog-validation @electric-sql/pglite
// node test/performance/catalog_sql_test.mjs [--million]
import assert from 'node:assert/strict';
import { readFile, writeFile } from 'node:fs/promises';
import { PGlite } from '../../build/catalog-validation/node_modules/@electric-sql/pglite/dist/index.js';

const db = new PGlite();
await db.exec(`
  create role anon; create role authenticated;
  create schema auth;
  create function auth.uid() returns uuid language sql stable as $$ select null::uuid $$;
  create table shops(id uuid primary key, name text, status text);
  create table categories(id uuid primary key, name text);
  create table products(id uuid primary key default gen_random_uuid(), shop_id uuid references shops,
    category_id uuid references categories, name text not null, description text, details jsonb,
    price numeric not null, original_price numeric, discount_amount numeric, discount_percent integer,
    offer_title text, offer_starts_at timestamptz, offer_ends_at timestamptz,
    status text not null, created_at timestamptz not null default now(),
    updated_at timestamptz not null default now());
  create table product_reviews(id uuid primary key default gen_random_uuid(), product_id uuid references products on delete cascade, rating int);
  create index on product_reviews(product_id);
  create table product_images(id uuid primary key default gen_random_uuid(), product_id uuid references products on delete cascade, file_path text, kind text, sort_order int);
  create index on product_images(product_id, kind, sort_order);
  create table product_variants(id uuid primary key default gen_random_uuid(), product_id uuid references products on delete cascade,
    color text, size text, stock int, is_active boolean);
  create index on product_variants(product_id, is_active, stock);
  create table favorites(customer_id uuid, product_id uuid references products on delete cascade);
  alter table products enable row level security;
  create policy published_read on products for select using(status = 'published');
  grant usage on schema public, auth to anon, authenticated;
  grant select on all tables in schema public to anon, authenticated;
`);
await db.exec(await readFile('supabase/migrations/048_reliable_cursor_catalog.sql', 'utf8'));
await db.exec(await readFile('supabase/migrations/049_staff_inventory_cursors.sql', 'utf8'));
await db.exec(`
  insert into shops values ('00000000-0000-0000-0000-000000000001','متجر الأناقة','approved');
  insert into categories values ('00000000-0000-0000-0000-000000000002','قمصان');
  insert into products(shop_id, category_id, name, description, price, status, created_at)
  select '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002',
    'قميص ' || (g % 7), 'قطن', 10 + (g % 4), case when g % 10 = 0 then 'draft' else 'published' end,
    '2026-01-01'::timestamptz + (g % 3) * interval '1 minute'
  from generate_series(1, 200) g;
  insert into product_variants(product_id,color,size,stock,is_active) select id,'أحمر','M',3,true from products;
  insert into product_images(product_id,file_path,kind,sort_order)
    select id,'https://example.com/storage/v1/object/public/product-media/u/gallery/thumb-v1-jpg_photo.jpg','gallery',0 from products;
  analyze;
`);
const rpc = async (sort = 'newest', cursor = null, extra = {}) => {
  const params = { p_sort: sort, p_cursor: cursor, p_limit: 18, ...extra };
  const entries = Object.entries(params);
  return (await db.query(`select public.get_catalog_page(${entries.map(([k], i) => `${k} => $${i + 1}`).join(',')}) data`,
    entries.map(([k, v]) => k === 'p_cursor' && v !== null ? JSON.stringify(v) : v))).rows[0].data;
};

for (const sort of ['newest','price_asc','price_desc','name_asc','rating_desc']) {
  let cursor = null;
  const seen = new Set();
  for (;;) {
    const page = await rpc(sort, cursor);
    assert.ok(page.length <= 18);
    for (const row of page) {
      assert.equal(seen.has(row.id), false, `duplicate in ${sort}`);
      seen.add(row.id);
      assert.equal(row.status, 'published');
      assert.ok(row.cover_image.endsWith('.thumb.jpg'));
    }
    if (page.length < 18) break;
    cursor = page.at(-1).cursor;
  }
  assert.equal(seen.size, 180, sort);
}
assert.equal((await rpc('newest',null,{p_search:'قميص'})).length, 18);
assert.equal((await rpc('newest',null,{p_search:'أحمر'})).length, 18);
assert.equal((await rpc('newest',null,{p_search:'الأناقة'})).length, 18);
assert.equal((await rpc('newest',null,{p_search:'not-present'})).length, 0);
assert.equal((await rpc('newest',null,{p_color:'أزرق'})).length, 0);
assert.ok((await rpc('newest',null,{p_min_price:12,p_max_price:12})).every(p => Number(p.price) === 12));
await assert.rejects(rpc('newest', {id:'00000000-0000-0000-0000-000000000001',sort:'price_asc'}));

const productId = (await rpc())[0].id;
const reviewId = (await db.query('insert into product_reviews(product_id,rating) values ($1,2) returning id',[productId])).rows[0].id;
let rating = (await db.query('select catalog_rating_avg, catalog_rating_count from products where id=$1',[productId])).rows[0];
assert.equal(Number(rating.catalog_rating_avg),2);
assert.equal(rating.catalog_rating_count,1);
await db.query('update products set catalog_rating_avg=5,catalog_rating_count=999 where id=$1',[productId]);
rating = (await db.query('select catalog_rating_avg, catalog_rating_count from products where id=$1',[productId])).rows[0];
assert.equal(Number(rating.catalog_rating_avg),2);
await db.query('update product_reviews set rating=4 where id=$1',[reviewId]);
assert.equal(Number((await db.query('select catalog_rating_avg from products where id=$1',[productId])).rows[0].catalog_rating_avg),4);
await db.query('delete from product_reviews where id=$1',[reviewId]);
assert.equal((await db.query('select catalog_rating_count from products where id=$1',[productId])).rows[0].catalog_rating_count,0);

await db.exec('set role anon');
assert.equal((await rpc()).length,18);
await assert.rejects(db.query('insert into product_reviews(product_id,rating) values ($1,5)',[productId]));
await db.exec('reset role');
console.log('PASS: migration, all five cursor orders with ties, text/variant/shop search, filters, ratings, and anon permissions.');

if (process.argv.includes('--million')) {
  console.log('Seeding 1,000,000 synthetic products in isolated PostgreSQL WASM (no remote writes)...');
  await db.exec(`insert into products(shop_id, category_id, name, price, status, created_at)
    select '00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002',
      'benchmark ' || g, 10 + (g % 400), 'published',
      '2025-01-01'::timestamptz + g * interval '1 second' from generate_series(1,1000000) g;
    analyze products;`);
  const samples = [];
  let cursor = null;
  for (let i=0; i<40; i++) {
    const start = performance.now(); const rows = await rpc('newest',cursor);
    samples.push(performance.now()-start); cursor=rows.at(-1).cursor;
  }
  // Deliberately jump deep once during benchmark setup, never in the app API.
  const deep = (await db.query(`select jsonb_build_object('id',id,'created_at',created_at,'sort','newest') cursor
    from products where status='published' order by created_at desc,id desc offset 900000 limit 1`)).rows[0].cursor;
  const deepStart=performance.now(); await rpc('newest',deep); const deepMs=performance.now()-deepStart;
  const plan=(await db.query(`explain (analyze,buffers,format json) select id,created_at from products
    where status='published' and (created_at,id)<($1::timestamptz,$2::uuid)
    order by created_at desc,id desc limit 18`,[deep.created_at,deep.id])).rows;
  samples.sort((a,b)=>a-b);
  const report={environment:'Local PGlite PostgreSQL WASM; synthetic products, not Supabase capacity proof',
    products:1000200, samples:samples.length, p50Ms:samples[20],p95Ms:samples[38],deepCursorMs:deepMs,plan};
  await writeFile('build/catalog-validation/benchmark.json',JSON.stringify(report,null,2));
  console.log(JSON.stringify(report,null,2));
}
await db.close();
