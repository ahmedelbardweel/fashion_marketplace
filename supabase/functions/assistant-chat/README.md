# Cloud product assistant

Web and opt-in cloud builds use Groq (`qwen/qwen3.8-27b`) through this Edge
Function. There is no model download gate, keyword-parser shortcut or silent local
fallback in cloud mode. The existing phone speech recognition and TTS provide
spoken input/output; recognition quality and installed voices depend on the device.

## Activate the free trial

1. Create a Groq API key at https://console.groq.com/keys on the **Free plan**.
   Provider eligibility and account limits vary.
2. In the connected Supabase project's **Edge Functions → Secrets**, add
   `GROQ_API_KEY`. Do not put it in Flutter `.env`, source code, chat, or Git.
3. The default is `qwen/qwen3.8-27b`. Optional `GROQ_ASSISTANT_MODEL` must match
   that model; unsupported values fail explicitly. The previous Gemini secrets
   are no longer read. There is no fallback to Gemini or another model. The app
   cannot determine billing status; keep the account on the Free plan.
4. Apply `supabase/migrations/058_assistant_request_budget.sql` only if not already
   applied. Switching providers does not require a new database migration.
5. Deploy from this repository using Supabase CLI:

   ```sh
   supabase functions deploy assistant-chat --project-ref YOUR_PROJECT_REF --no-verify-jwt
   ```

   JWT gateway verification is disabled because the function explicitly verifies
   the bearer session with `/auth/v1/user`, then checks the active profile. Every
   database operation uses the **caller's JWT and anon key**, never a service key.
   Deploy both `index.ts` and imported `core.mjs` if using the dashboard editor.
6. Rebuild/run Flutter. Sign in, open Voice AI or chat and try:
   - `بدي اشي للبرد، بس ما يتعدى مية وخمسين`
   - `لا مش الأسود، ورجيني لون ثاني بنفس الميزانية`
   - `الثاني شو خامته؟` / `طيب في مقاس لارج؟`
   - An ambiguous request should receive a short clarification.

The Groq integration is tested offline; live latency and Palestinian Arabic
quality still need verification with your Groq key and a phone. This is a preview
model, so availability can change. Do not equate advertised token throughput with
end-to-end voice response time.

## Selection and limits (checked 2026-12-13)

- Groq documents 30 requests/minute, 1,000 requests/day, 8,000 tokens/minute and
  200,000 tokens/day for this model: https://console.groq.com/docs/rate-limits.
  Account-specific limits: https://console.groq.com/settings/limits.
  These are shared organization limits, not allowances for each app user.
- A conversational answer commonly uses one provider call; product search often
  uses two (tool selection, then response from retrieved facts). The daily request
  ceiling is not a promise of 1,000 completed chats; token limits can bind first.
- Qwen supports tool calling and multilingual dialogue. Non-thinking mode
  (`reasoning_effort: none`) and hidden reasoning reduce output overhead:
  https://console.groq.com/docs/model/qwen/qwen3.8-27b.
- Up to eight recent messages / 8,000 characters are forwarded as history;
  old turns are removed whole. Replies have a 900-token output ceiling.
- Each provider call has a 30-second deadline with a 90-second round-loop budget.
  The app transport allows 115 seconds. These are maximum waits, not latency claims.
- Cerebras was considered but currently offers $5 trial credit requiring a payment
  method and expiring after 30 days, rather than the recurring free allowance wanted:
  https://inference-docs.cerebras.ai/support/rate-limits.

## Scope and privacy

- Read-only product search/details. Customer: published products in approved
  shops. Shop: its own products. Admin: platform products, excluding deleted rows.
- No arbitrary SQL, account changes, order mutations, customer profiles,
  addresses, contact details, sales reports or payment data are model tools.
- The UI discloses that conversation and public product facts are sent to Groq.
  Do not enter personal/confidential information.
  Email/phone-pattern redaction is best effort, not a general PII detector.
- Only an allowlist of public product facts goes to the provider. Non-public
  product facts are sent directly to the authorized app, rendered and spoken
  locally. These locally appended facts are excluded from cloud history.
  The model cannot compare or reason about withheld private facts.
- Chat history is memory-only, bounded to recent turns, cleared on reset/account
  change, and never stored in this function. Provider retention is governed by
  https://console.groq.com/docs/your-data. Review Groq Data Controls for zero
  data retention settings; do not assume that provider-side retention is disabled.
- 30 requests per user per UTC day, at least 3 seconds between attempts. The
  database counter is atomic across function instances. Each request can make
  at most four model calls, with at most three tools in each response.
- Provider 429, missing keys, invalid sessions, timeouts and setup failures have
  explicit errors. An explicit provider 503 is retried once after one second,
  within the four-call limit and the remaining request time budget. Quota errors
  and timeouts are not retried. No paid fallback or automatic retry storm.
- Mobile defaults to local Qwen3.5-2B inference. First use queues a 1.28 GB
  background download. Product queries still require Supabase connectivity.
  Build with `--dart-define=ASSISTANT_MODE=cloud` to use this function on mobile.

## Tests

```sh
node --test supabase/functions/assistant-chat/core.test.mjs
flutter test test/core/ai/assistant_cloud_controller_test.dart
```

Offline tests verify session/role scope, RLS headers, private-field suppression,
history, tool-call IDs, quotas, and client speech/cancellation behavior. They do
not replace live RLS tests or a real Groq/device conversation.
