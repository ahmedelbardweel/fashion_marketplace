import { createHandler } from './core.mjs';

Deno.serve(createHandler({
  supabaseUrl: Deno.env.get('SUPABASE_URL'),
  anonKey: Deno.env.get('SUPABASE_ANON_KEY'),
  groqKey: Deno.env.get('GROQ_API_KEY'),
  model: Deno.env.get('GROQ_ASSISTANT_MODEL') || 'qwen/qwen3.8-27b',
}));
