// Explicit maintenance command; never runs in the app or during migrations.
// npm install --prefix tool/catalog
// SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... node tool/catalog/backfill_thumbnails.mjs
import sharp from 'sharp';
import { createHash } from 'node:crypto';
const {SUPABASE_URL:base,SUPABASE_SERVICE_ROLE_KEY:key}=process.env;
if(!base || !key) throw Error('Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in the environment');
const origin=new URL(base).origin;
const maxImages=Number(process.env.MAX_IMAGES ?? 1000);
if(!Number.isInteger(maxImages) || maxImages<1 || maxImages>10000) throw Error('MAX_IMAGES must be 1..10000');
const headers={apikey:key,Authorization:`Bearer ${key}`};
const request=async (url,options={})=>{
  const res=await fetch(url,{...options,signal:AbortSignal.timeout(30000)});
  if(!res.ok) throw Error(`HTTP ${res.status}`);
  return res;
};
let cursor=process.env.AFTER_ID ?? '', scanned=0, updated=0, skipped=0, failed=0;
while(scanned<maxImages){
  const query=new URL(`${origin}/rest/v1/product_images`);
  query.search=new URLSearchParams({select:'id,file_path',thumbnail_path:'is.null',kind:'eq.gallery',
    order:'id.asc',limit:String(Math.min(50,maxImages-scanned)),...(cursor?{id:`gt.${cursor}`}:{})});
  const rows=await (await request(query,{headers})).json();
  if(!rows.length) break;
  for(const row of rows){
    scanned++;cursor=row.id;
    try{
      const source=new URL(row.file_path);
      if(source.origin!==origin || !source.pathname.startsWith('/storage/v1/object/public/product-media/')){
        skipped++;continue;
      }
      const res=await request(source);
      if(Number(res.headers.get('content-length'))>20*1024*1024) throw Error('Image exceeds 20MB');
      const chunks=[];let size=0;
      for await(const chunk of res.body){
        size+=chunk.length;if(size>20*1024*1024) throw Error('Image exceeds 20MB');chunks.push(chunk);
      }
      const input=Buffer.concat(chunks);
      const pipeline=sharp(input,{limitInputPixels:40000000}).rotate().resize({width:420,height:420,fit:'inside',withoutEnlargement:true});
      const alpha=(await pipeline.metadata()).hasAlpha;
      const bytes=await (alpha?pipeline.png():pipeline.jpeg({quality:75})).toBuffer();
      const ext=alpha?'png':'jpg',type=alpha?'image/png':'image/jpeg';
      const hash=createHash('sha256').update(bytes).digest('hex').slice(0,20);
      const path=`thumbnails/v1/${row.id}/${hash}.${ext}`;
      await request(`${origin}/storage/v1/object/product-media/${path}`,{method:'POST',
        headers:{...headers,'Content-Type':type,'Cache-Control':'max-age=31536000','x-upsert':'true'},body:bytes});
      const patch=new URL(`${origin}/rest/v1/product_images`);
      patch.search=new URLSearchParams({id:`eq.${row.id}`,file_path:`eq.${row.file_path}`,thumbnail_path:'is.null'});
      const changed=await (await request(patch,{method:'PATCH',headers:{...headers,'Content-Type':'application/json',Prefer:'return=representation'},
        body:JSON.stringify({thumbnail_path:`${origin}/storage/v1/object/public/product-media/${path}`})})).json();
      updated+=changed.length;
    }catch(error){failed++;console.error(`Image ${row.id}: ${error.message}`);}
  }
  console.log(JSON.stringify({scanned,updated,skipped,failed,resumeAfter:cursor}));
}
// Leave failed rows unset. Rerunning from the start retries them and skips successes.
if(failed)process.exitCode=1;
