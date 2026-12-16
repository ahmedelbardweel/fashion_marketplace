// @ts-nocheck
// Self-contained single-file Supabase Edge Function for INSHOW Arabic & English
// Neural Voice with 2-Provider Free Cascade:
//   1) Primary: Fish Audio (`s3-pro-free`) — $0.00 fair-use developer tier,
//      fast MP3 output, supports custom Palestinian/Levantine voice IDs.
//   2) Automatic Backup: Gemini Flash TTS (`gemini-3.8-flash-lite-tts` ->
//      `gemini-3.8-flash-tts` -> `gemini-3.1-flash-tts-preview`).
// Zero external imports — ready for direct paste in Supabase Dashboard.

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
  view.setUint32(16, 16, true);
  view.setUint16(20, 1, true);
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

async function tryFishAudio({ text, female, apiKey, model, maleVoiceId, femaleVoiceId, signal }) {
  if (!apiKey) return null;
  const referenceId = (female ? (femaleVoiceId || maleVoiceId) : (maleVoiceId || femaleVoiceId)).trim();
  const payload = {
    text,
    format: 'mp3',
    ...(referenceId ? { reference_id: referenceId } : {}),
  };
  try {
    const res = await fetch('https://api.fish.audio/v1/tts', {
      method: 'POST',
      signal,
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
        model,
      },
      body: JSON.stringify(payload),
    });
    if (!res.ok) {
      await res.body?.cancel().catch(() => {});
      return { ok: false, status: res.status };
    }
    const bytes = new Uint8Array(await res.arrayBuffer());
    if (bytes.byteLength < 64) {
      return { ok: false, status: 502 };
    }
    return { ok: true, bytes, contentType: 'audio/mpeg', provider: 'fish-audio' };
  } catch (_) {
    return { ok: false, status: 502 };
  }
}

async function tryGeminiTts({ text, female, apiKey, primaryModel, signal }) {
  if (!apiKey) return null;
  const voiceName = female ? 'Aoede' : 'Orus';
  const candidateModels = [...new Set([
    primaryModel,
    'gemini-3.8-flash-lite-tts',
    'gemini-3.8-flash-tts',
    'gemini-3.1-flash-tts-preview',
  ])];
  const requestBody = JSON.stringify({
    contents: [{ parts: [{ text }] }],
    generationConfig: {
      responseModalities: ['AUDIO'],
      speechConfig: {
        voiceConfig: {
          prebuiltVoiceConfig: { voiceName },
        },
      },
    },
  });

  let lastStatus = 502;
  for (const candidateModel of candidateModels) {
    try {
      const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(candidateModel)}:generateContent`;
      const res = await fetch(endpoint, {
        method: 'POST',
        signal,
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': apiKey,
        },
        body: requestBody,
      });
      if (!res.ok) {
        lastStatus = res.status;
        if (res.status === 429 || res.status === 404 || res.status === 503) {
          await res.body?.cancel().catch(() => {});
          continue;
        }
        await res.body?.cancel().catch(() => {});
        return { ok: false, status: res.status };
      }

      const payload = await res.json();
      const parts = payload?.candidates?.[0]?.content?.parts || [];
      const audioPart = parts.find((p) => p?.inlineData?.data);
      const b64 = audioPart?.inlineData?.data;
      const mimeType = audioPart?.inlineData?.mimeType || 'audio/L16;codec=pcm;rate=24000';
      if (typeof b64 !== 'string' || !b64) {
        lastStatus = 502;
        continue;
      }

      const rawBytes = decodeBase64(b64);
      const lowerMime = String(mimeType).toLowerCase();
      const bytes =
        lowerMime.includes('wav') || lowerMime.includes('mpeg') || lowerMime.includes('mp3')
          ? rawBytes
          : wrapPcmAsWav(rawBytes, extractSampleRate(mimeType));
      const contentType =
        lowerMime.includes('mpeg') || lowerMime.includes('mp3')
          ? 'audio/mpeg'
          : 'audio/wav';
      return { ok: true, bytes, contentType, provider: 'gemini' };
    } catch (_) {
      lastStatus = 502;
    }
  }
  return { ok: false, status: lastStatus };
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
  const fishKey = (Deno.env.get('FISH_AUDIO_API_KEY') || '').trim();
  const fishModel = (Deno.env.get('FISH_AUDIO_MODEL') || 's3-pro-free').trim();
  const fishMaleVoiceId = (Deno.env.get('FISH_VOICE_MALE_ID') || '').trim();
  const fishFemaleVoiceId = (Deno.env.get('FISH_VOICE_FEMALE_ID') || '').trim();
  const geminiKey = (Deno.env.get('GEMINI_API_KEY') || '').trim();
  const geminiModel = (Deno.env.get('GEMINI_TTS_MODEL') || 'gemini-3.8-flash-lite-tts').trim();

  if (!fishKey && !geminiKey) {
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

  // Keep spoken clips snappy & within free-tier character limits (Fish free: ~500 chars)
  const maxChars = fishKey ? 500 : 650;
  const text = rawText.length > maxChars ? rawText.slice(0, maxChars).trim() : rawText;
  const female = body?.female === true;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 16000);

  try {
    let lastStatus = 502;

    // Tier 1: Fish Audio (`s3-pro-free` — Chinese $0.00 fair-use neural TTS)
    if (fishKey) {
      const fishResult = await tryFishAudio({
        text,
        female,
        apiKey: fishKey,
        model: fishModel,
        maleVoiceId: fishMaleVoiceId,
        femaleVoiceId: fishFemaleVoiceId,
        signal: controller.signal,
      });
      if (fishResult?.ok) {
        return new Response(fishResult.bytes, {
          status: 200,
          headers: {
            ...cors,
            'Content-Type': fishResult.contentType,
            'X-TTS-Provider': fishResult.provider,
            'Cache-Control': 'no-store',
          },
        });
      }
      if (fishResult?.status) lastStatus = fishResult.status;
    }

    // Tier 2: Automatic fallback to Gemini 3.8 Flash TTS 3-model cascade
    if (geminiKey) {
      const geminiResult = await tryGeminiTts({
        text,
        female,
        apiKey: geminiKey,
        primaryModel: geminiModel,
        signal: controller.signal,
      });
      if (geminiResult?.ok) {
        return new Response(geminiResult.bytes, {
          status: 200,
          headers: {
            ...cors,
            'Content-Type': geminiResult.contentType,
            'X-TTS-Provider': geminiResult.provider,
            'Cache-Control': 'no-store',
          },
        });
      }
      if (geminiResult?.status) lastStatus = geminiResult.status;
    }

    if (lastStatus === 429) {
      return jsonResponse({ error: 'tts_quota_exceeded' }, 429);
    }
    if (lastStatus === 401 || lastStatus === 403) {
      return jsonResponse({ error: 'tts_auth_failed' }, 502);
    }
    return jsonResponse({ error: 'tts_upstream_error', status: lastStatus }, 502);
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
