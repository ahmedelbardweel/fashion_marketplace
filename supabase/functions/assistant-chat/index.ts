import { createHandler } from './core.mjs';

Deno.serve(createHandler({
  supabaseUrl: Deno.env.get('SUPABASE_URL'),
  anonKey: Deno.env.get('SUPABASE_ANON_KEY'),
  geminiKey: Deno.env.get('GEMINI_API_KEY'),
  model: Deno.env.get('GEMINI_ASSISTANT_MODEL') || 'gemini-3.8-flash',
}));
