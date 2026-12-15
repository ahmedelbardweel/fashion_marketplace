// @ts-nocheck
// Self-contained single-file Supabase Edge Function for INSHOW Palestinian
// Arabic & English Neural Voice via Gemini Flash TTS (free Google AI Studio
// tier). Zero external imports — ready for direct paste in Supabase Dashboard.

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const jsonResponse = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      ...cors,
      'Content-Type': 'application/json',
      'Cache-Control': 'no-store',
    },
  });

function decodeBase64(b64) {
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) {
    bytes[i] = bin.charCodeAt(i);
  }
  return bytes;
}

function wrapPcmAsWav(pcm, sampleRate = 24000, channels = 1, bitsPerSample = 16) {
  const byteRate = (sampleRate * channels * bitsPerSample) / 8;
  const blockAlign = (channels * bitsPerSample) / 8;
  const dataSize = pcm.byteLength;
  const wav = new Uint8Array(44 + dataSize);
  const view = new DataView(wav.buffer);

  const writeAscii = (offset, str) => {
    for (let i = 0; i < str.length; i++) {
      wav[offset + i] = str.charCodeAt(i);
    }
  };

  writeAscii(0, 'RIFF');
  view.setUint32(4, 36 + dataSize, true);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  view.setUint32(16, 16, true); // PCM fmt chunk size
  view.setUint16(20, 1, true); // AudioFormat = 1 (linear PCM)
  view.setUint16(22, channels, true);
  view.setUint32(24, sampleRate, true);
  view.setUint32(28, byteRate, true);
  view.setUint16(32, blockAlign, true);
  view.setUint16(34, bitsPerSample, true);
  writeAscii(36, 'data');
  view.setUint32(40, dataSize, true);
  wav.set(pcm, 44);
  return wav;
}

function extractSampleRate(mimeType) {
  const match = String(mimeType || '').match(/rate=(\d+)/i);
  const parsed = match ? Number(match[1]) : 24000;
  return Number.isFinite(parsed) && parsed >= 8000 && parsed <= 96000
    ? parsed
    : 24000;
}

async function verifyCaller(req, supabaseUrl, anonKey) {
  const authHeader = req.headers.get('authorization') || '';
  if (!authHeader.toLowerCase().startsWith('bearer ')) return false;
  try {
    const res = await fetch(`${supabaseUrl}/auth/v1/user`, {
      method: 'GET',
      headers: {
        Authorization: authHeader,
        apikey: anonKey,
      },
    });
    return res.ok;
  } catch (_) {
    return false;
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: cors });
  }
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'method_not_allowed' }, 405);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL') || '';
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') || '';
  const geminiKey = (Deno.env.get('GEMINI_API_KEY') || '').trim();
  const model = (Deno.env.get('GEMINI_TTS_MODEL') || 'gemini-2.5-flash-preview-tts').trim();

  if (!geminiKey) {
    return jsonResponse({ error: 'tts_unconfigured' }, 503);
  }

  if (supabaseUrl && anonKey) {
    const ok = await verifyCaller(req, supabaseUrl, anonKey);
    if (!ok) {
      return jsonResponse({ error: 'unauthorized' }, 401);
    }
  }

  let body;
  try {
    body = await req.json();
  } catch (_) {
    return jsonResponse({ error: 'invalid_json' }, 400);
  }

  const rawText = typeof body?.text === 'string' ? body.text.trim() : '';
  if (!rawText) {
    return jsonResponse({ error: 'empty_text' }, 400);
  }

  // Keep spoken clips snappy & within free-tier token budget
  const text = rawText.length > 650 ? rawText.slice(0, 650).trim() : rawText;
  const english = body?.english === true;
  const female = body?.female === true;

  // Warm natural prebuilt Gemini voices matched to INSHOW Men/Women themes
  const voiceName = female ? 'Aoede' : 'Orus';

  const prompt = english
    ? `Read warmly and naturally as a fashion stylist, exact text only:\n${text}`
    : `اقرأ النص التالي بلهجة فلسطينية طبيعية وودودة بدون أي إضافات:\n${text}`;

  const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 14000);

  try {
    const res = await fetch(endpoint, {
      method: 'POST',
      signal: controller.signal,
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': geminiKey,
      },
      body: JSON.stringify({
        contents: [
          {
            parts: [{ text: prompt }],
          },
        ],
        generationConfig: {
          responseModalities: ['AUDIO'],
          speechConfig: {
            voiceConfig: {
              prebuiltVoiceConfig: {
                voiceName,
              },
            },
          },
        },
      }),
    });

    if (!res.ok) {
      const errText = await res.text().catch(() => '');
      if (res.status === 429 || errText.includes('RESOURCE_EXHAUSTED')) {
        return jsonResponse({ error: 'tts_quota_exceeded' }, 429);
      }
      if (res.status === 401 || res.status === 403) {
        return jsonResponse({ error: 'tts_auth_failed' }, 502);
      }
      return jsonResponse({ error: 'tts_upstream_error', status: res.status }, 502);
    }

    const payload = await res.json();
    const parts = payload?.candidates?.[0]?.content?.parts || [];
    const audioPart = parts.find((p) => p?.inlineData?.data);
    const b64 = audioPart?.inlineData?.data;
    const mimeType = audioPart?.inlineData?.mimeType || 'audio/L16;codec=pcm;rate=24000';

    if (typeof b64 !== 'string' || !b64) {
      return jsonResponse({ error: 'tts_empty_audio' }, 502);
    }

    const rawBytes = decodeBase64(b64);
    const lowerMime = String(mimeType).toLowerCase();

    // If Gemini already returned WAV or MP3, pass through; otherwise wrap PCM in WAV header.
    const audioBytes =
      lowerMime.includes('wav') || lowerMime.includes('mpeg') || lowerMime.includes('mp3')
        ? rawBytes
        : wrapPcmAsWav(rawBytes, extractSampleRate(mimeType));
    const outContentType =
      lowerMime.includes('mpeg') || lowerMime.includes('mp3')
        ? 'audio/mpeg'
        : 'audio/wav';

    return new Response(audioBytes, {
      status: 200,
      headers: {
        ...cors,
        'Content-Type': outContentType,
        'Cache-Control': 'no-store',
      },
    });
  } catch (err) {
    const isTimeout = err && err.name === 'AbortError';
    return jsonResponse(
      { error: isTimeout ? 'tts_timeout' : 'tts_failed' },
      isTimeout ? 504 : 502,
    );
  } finally {
    clearTimeout(timer);
  }
});
