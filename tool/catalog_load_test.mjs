// Read-only HTTP benchmark. Run against STAGING with production-like data/RLS.
// SUPABASE_URL, SUPABASE_ANON_KEY; optionally CATALOG_TEST_JWT, USERS, PAGES.
// node tool/catalog_load_test.mjs
import { performance } from 'node:perf_hooks';
const {SUPABASE_URL:url,SUPABASE_ANON_KEY:key,CATALOG_TEST_JWT:jwt} = process.env;
if (!url || !key) throw Error('Set SUPABASE_URL and SUPABASE_ANON_KEY');
const users=Math.min(50,Math.max(1,Number(process.env.USERS ?? 5)));
const pages=Math.min(100,Math.max(1,Number(process.env.PAGES ?? 10)));
if (!Number.isInteger(users) || !Number.isInteger(pages)) throw Error('USERS/PAGES must be integers');
const times=[],bytes=[],errors=[];
await Promise.all(Array.from({length:users}, async () => {
  let cursor=null;
  const seen=new Set();
  for(let page=0;page<pages;page++) {
    const start=performance.now();
    try {
      const res=await fetch(`${url.replace(/\/$/,'')}/rest/v1/rpc/get_catalog_page`,{
        method:'POST',signal:AbortSignal.timeout(15000),
        headers:{apikey:key,Authorization:`Bearer ${jwt ?? key}`,'Content-Type':'application/json'},
        body:JSON.stringify({p_limit:18,p_sort:'newest',p_cursor:cursor})});
      const body=await res.text();
      if(!res.ok) throw Error(`HTTP ${res.status}`);
      const rows=JSON.parse(body);
      if(!Array.isArray(rows) || rows.length>18) throw Error('Invalid bounded page');
      for(const row of rows) {
        if(seen.has(row.id)) throw Error('Duplicate product across cursor pages');
        seen.add(row.id);
      }
      times.push(performance.now()-start);bytes.push(Buffer.byteLength(body));
      if(rows.length<18) break;
      cursor=rows.at(-1).cursor;
      if(!cursor) throw Error('Missing continuation cursor');
    } catch(error) { errors.push(error.message); break; }
  }
}));
times.sort((a,b)=>a-b);
const percentile=p=>times.length ? times[Math.min(times.length-1,Math.floor(times.length*p))] : null;
console.log(JSON.stringify({users,pages,successfulRequests:times.length,failures:errors.length,
  p50Ms:percentile(.5),p95Ms:percentile(.95),maxBytes:bytes.length?Math.max(...bytes):0,errors},null,2));
if(errors.length) process.exitCode=1;
