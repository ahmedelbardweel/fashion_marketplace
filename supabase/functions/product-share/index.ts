// Deploy with:
//   supabase functions deploy product-share --no-verify-jwt
//
// Optional Edge Function secrets (set once your app is published on the stores):
//   supabase secrets set PLAY_STORE_URL=https://play.google.com/store/apps/details?id=com.example.fashion_marketplace
//   supabase secrets set APP_STORE_URL=https://apps.apple.com/app/idXXXXXXXXXX

const SUPABASE_URL = (Deno.env.get('SUPABASE_URL') ?? '').replace(/\/+$/, '');
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const PLAY_STORE_URL = (Deno.env.get('PLAY_STORE_URL') ?? '').trim();
const APP_STORE_URL = (Deno.env.get('APP_STORE_URL') ?? '').trim();

const BOT_UA_RE =
  /whatsapp|facebookexternalhit|facebot|telegrambot|twitterbot|slackbot|discordbot|linkedinbot|applebot|pinterest|googlebot|bingbot|skypeuripreview/i;

function escapeHtml(value: string): string {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function formatPrice(amount: number, isEn: boolean): string {
  const fixed = Number.isFinite(amount) ? amount.toFixed(2) : '0.00';
  return isEn ? `₪${fixed}` : `${fixed} ₪`;
}

interface ProductImageRow {
  file_path?: string | null;
  kind?: string | null;
  sort_order?: number | null;
}

interface ProductRow {
  id: string;
  name?: string | null;
  name_en?: string | null;
  description?: string | null;
  description_en?: string | null;
  price?: number | string | null;
  original_price?: number | string | null;
  discount_percent?: number | null;
  shops?: { name?: string | null; name_en?: string | null } | null;
  categories?: { name?: string | null; name_en?: string | null } | null;
  product_images?: ProductImageRow[] | null;
}

async function fetchProduct(productId: string): Promise<ProductRow | null> {
  if (!SUPABASE_URL || !SERVICE_ROLE_KEY || !productId) return null;

  const select = [
    'id',
    'name',
    'name_en',
    'description',
    'description_en',
    'price',
    'original_price',
    'discount_percent',
    'shops(name,name_en)',
    'categories(name,name_en)',
    'product_images(file_path,kind,sort_order)',
  ].join(',');

  const endpoint =
    `${SUPABASE_URL}/rest/v1/products?id=eq.${encodeURIComponent(productId)}` +
    `&select=${encodeURIComponent(select)}&limit=1`;

  try {
    const res = await fetch(endpoint, {
      headers: {
        apikey: SERVICE_ROLE_KEY,
        Authorization: `Bearer ${SERVICE_ROLE_KEY}`,
        Accept: 'application/json',
      },
    });
    if (!res.ok) return null;
    const rows = (await res.json()) as ProductRow[];
    return Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
  } catch {
    return null;
  }
}

function pickCoverImage(images: ProductImageRow[] | null | undefined): string {
  if (!Array.isArray(images) || images.length === 0) return '';
  const valid = images
    .filter((img) => typeof img.file_path === 'string' && img.file_path.trim().startsWith('http'))
    .sort((a, b) => {
      const aGallery = a.kind === 'gallery' ? 0 : 1;
      const bGallery = b.kind === 'gallery' ? 0 : 1;
      if (aGallery !== bGallery) return aGallery - bGallery;
      return (a.sort_order ?? 0) - (b.sort_order ?? 0);
    });
  return valid[0]?.file_path?.trim() ?? '';
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response(null, {
      status: 204,
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
      },
    });
  }

  const url = new URL(req.url);
  const pathParts = url.pathname.split('/').filter(Boolean);
  let productId = (url.searchParams.get('id') ?? url.searchParams.get('product_id') ?? '').trim();
  if (!productId) {
    const pIdx = pathParts.findIndex((seg) => seg === 'p' || seg === 'product');
    if (pIdx >= 0 && pathParts[pIdx + 1]) {
      productId = decodeURIComponent(pathParts[pIdx + 1]).trim();
    }
  }

  const isEn = (url.searchParams.get('lang') ?? '').toLowerCase() === 'en';
  const ua = req.headers.get('user-agent') ?? '';
  const isBot = BOT_UA_RE.test(ua);
  const isIos = /iphone|ipad|ipod/i.test(ua);
  const isAndroid = /android/i.test(ua);

  const deepLink = productId
    ? `inshow://product/${encodeURIComponent(productId)}`
    : 'inshow://product';

  // For real mobile browsers (not social preview crawlers), return a direct
  // HTTP 302 redirect to the app deep link. Supabase Edge Functions sandbox
  // HTML/JS on *.supabase.co, so a server-side 302 redirect is the reliable
  // way to launch the Inshow app immediately on Android & iOS without showing
  // raw text/JSON or getting blocked by CSP.
  if (!isBot && productId && (isAndroid || isIos)) {
    return new Response(null, {
      status: 302,
      headers: {
        Location: deepLink,
        'Cache-Control': 'no-store',
        'Access-Control-Allow-Origin': '*',
      },
    });
  }

  const product = productId ? await fetchProduct(productId) : null;

  const title = (isEn ? product?.name_en || product?.name : product?.name || product?.name_en)?.trim() ||
    (isEn ? 'Discover Fashion on Inshow' : 'تسوّق أحدث الأزياء على Inshow');
  const category = (
    isEn
      ? product?.categories?.name_en || product?.categories?.name
      : product?.categories?.name || product?.categories?.name_en
  )?.trim() || '';
  const shop = (
    isEn
      ? product?.shops?.name_en || product?.shops?.name
      : product?.shops?.name || product?.shops?.name_en
  )?.trim() || '';
  const rawDesc = (
    isEn
      ? product?.description_en || product?.description
      : product?.description || product?.description_en
  )?.replace(/\s+/g, ' ').trim() || '';

  const priceNum = Number(product?.price ?? 0);
  const originalNum = Number(product?.original_price ?? 0);
  const discountPercent = Number(product?.discount_percent ?? 0);
  const hasOffer = discountPercent > 0 && originalNum > priceNum;
  const priceText = product ? formatPrice(priceNum, isEn) : '';
  const originalText = hasOffer ? formatPrice(originalNum, isEn) : '';
  const imageUrl = pickCoverImage(product?.product_images);

  const ogTitle = product ? `${title} · ${priceText}` : title;
  const descParts: string[] = [];
  if (category) descParts.push(isEn ? `Category: ${category}` : `التصنيف: ${category}`);
  if (shop) descParts.push(shop);
  if (rawDesc) {
    descParts.push(rawDesc.length > 150 ? `${rawDesc.slice(0, 147).trimEnd()}…` : rawDesc);
  }
  const ogDescription =
    descParts.join(' · ') ||
    (isEn ? 'Shop this item on the Inshow app.' : 'تصفّح هذا المنتج واطلبه مباشرة عبر تطبيق Inshow.');

  const preferredStoreUrl = isIos
    ? APP_STORE_URL || PLAY_STORE_URL
    : isAndroid
    ? PLAY_STORE_URL || APP_STORE_URL
    : PLAY_STORE_URL || APP_STORE_URL;

  const dir = isEn ? 'ltr' : 'rtl';
  const langAttr = isEn ? 'en' : 'ar';

  const metaRefresh = !isBot && productId
    ? `<meta http-equiv="refresh" content="0;url=${escapeHtml(deepLink)}" />`
    : '';

  const storeButtonsHtml = [
    PLAY_STORE_URL
      ? `<a class="btn secondary" href="${escapeHtml(PLAY_STORE_URL)}">${isEn ? 'Get on Google Play' : 'تحميل من Google Play'}</a>`
      : '',
    APP_STORE_URL
      ? `<a class="btn secondary" href="${escapeHtml(APP_STORE_URL)}">${isEn ? 'Download on App Store' : 'تحميل من App Store'}</a>`
      : '',
  ]
    .filter(Boolean)
    .join('\n');

  const html = `<!doctype html>
<html lang="${langAttr}" dir="${dir}">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>${escapeHtml(ogTitle)} | Inshow</title>
  <meta name="description" content="${escapeHtml(ogDescription)}" />
  <meta property="og:type" content="product" />
  <meta property="og:site_name" content="Inshow" />
  <meta property="og:title" content="${escapeHtml(ogTitle)}" />
  <meta property="og:description" content="${escapeHtml(ogDescription)}" />
  <meta property="og:url" content="${escapeHtml(url.toString())}" />
  ${imageUrl ? `<meta property="og:image" content="${escapeHtml(imageUrl)}" />` : ''}
  ${imageUrl ? `<meta property="og:image:alt" content="${escapeHtml(title)}" />` : ''}
  <meta name="twitter:card" content="${imageUrl ? 'summary_large_image' : 'summary'}" />
  <meta name="twitter:title" content="${escapeHtml(ogTitle)}" />
  <meta name="twitter:description" content="${escapeHtml(ogDescription)}" />
  ${imageUrl ? `<meta name="twitter:image" content="${escapeHtml(imageUrl)}" />` : ''}
  ${metaRefresh}
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: #f6f7f9;
      color: #111827;
      min-height: 100vh;
      display: flex;
      align-items: center;
      justify-content: center;
      padding: 20px;
    }
    .card {
      width: 100%;
      max-width: 420px;
      background: #ffffff;
      border: 1px solid #e5e7eb;
      border-radius: 26px;
      overflow: hidden;
      box-shadow: 0 12px 32px rgba(0, 0, 0, 0.06);
    }
    .media {
      position: relative;
      width: 100%;
      aspect-ratio: 4 / 3;
      background: #f3f4f6;
      display: flex;
      align-items: center;
      justify-content: center;
      overflow: hidden;
    }
    .media img {
      width: 100%;
      height: 100%;
      object-fit: cover;
    }
    .badge {
      position: absolute;
      top: 14px;
      inset-inline-start: 14px;
      background: #ef4444;
      color: #fff;
      font-size: 12px;
      font-weight: 700;
      padding: 5px 10px;
      border-radius: 999px;
    }
    .body { padding: 20px; }
    .meta {
      display: flex;
      flex-wrap: wrap;
      gap: 8px;
      margin-bottom: 10px;
    }
    .pill {
      background: #f3f4f6;
      color: #4b5563;
      border: 1px solid #e5e7eb;
      border-radius: 999px;
      padding: 4px 10px;
      font-size: 12px;
      font-weight: 600;
    }
    h1 { font-size: 20px; line-height: 1.35; margin-bottom: 10px; }
    .price-row {
      display: flex;
      align-items: baseline;
      gap: 10px;
      margin-bottom: 12px;
    }
    .price { font-size: 22px; font-weight: 800; color: #2563eb; }
    .old-price { font-size: 14px; color: #9ca3af; text-decoration: line-through; }
    .desc {
      font-size: 14px;
      line-height: 1.6;
      color: #4b5563;
      margin-bottom: 20px;
    }
    .actions { display: flex; flex-direction: column; gap: 10px; }
    .btn {
      display: block;
      text-align: center;
      text-decoration: none;
      font-weight: 700;
      font-size: 15px;
      padding: 14px 16px;
      border-radius: 16px;
    }
    .btn.primary { background: #2563eb; color: #ffffff; }
    .btn.secondary { background: #f3f4f6; color: #111827; border: 1px solid #e5e7eb; }
    .brand {
      text-align: center;
      font-size: 12px;
      color: #9ca3af;
      margin-top: 14px;
    }
  </style>
</head>
<body>
  <main class="card">
    ${
      imageUrl
        ? `<div class="media"><img src="${escapeHtml(imageUrl)}" alt="${escapeHtml(title)}" />${
            hasOffer ? `<span class="badge">-${discountPercent}%</span>` : ''
          }</div>`
        : ''
    }
    <div class="body">
      ${
        category || shop
          ? `<div class="meta">${category ? `<span class="pill">${escapeHtml(category)}</span>` : ''}${
              shop ? `<span class="pill">${escapeHtml(shop)}</span>` : ''
            }</div>`
          : ''
      }
      <h1>${escapeHtml(title)}</h1>
      ${
        priceText
          ? `<div class="price-row"><span class="price">${escapeHtml(priceText)}</span>${
              originalText ? `<span class="old-price">${escapeHtml(originalText)}</span>` : ''
            }</div>`
          : ''
      }
      ${rawDesc ? `<p class="desc">${escapeHtml(rawDesc)}</p>` : ''}
      <div class="actions">
        <a class="btn primary" href="${escapeHtml(deepLink)}">${
    isEn ? 'Open in Inshow App' : 'فتح في تطبيق Inshow'
  }</a>
        ${storeButtonsHtml}
      </div>
      <div class="brand">Inshow</div>
    </div>
  </main>
  ${
    !isBot && preferredStoreUrl
      ? `<script>
    (function() {
      var appUrl = ${JSON.stringify(deepLink)};
      var storeUrl = ${JSON.stringify(preferredStoreUrl)};
      var hidden = false;
      document.addEventListener('visibilitychange', function() {
        if (document.hidden) hidden = true;
      });
      window.location.href = appUrl;
      setTimeout(function() {
        if (!hidden && storeUrl) window.location.href = storeUrl;
      }, 1400);
    })();
  </script>`
      : ''
  }
</body>
</html>`;

  return new Response(html, {
    status: 200,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'public, max-age=120, s-maxage=300',
    },
  });
});
