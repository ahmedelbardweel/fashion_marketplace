# Cloud product assistant

Default app mode now uses a Gemini conversational tool loop through this Edge
Function. There is no model download gate, keyword-parser shortcut or silent local
fallback in cloud mode. The existing phone speech recognition and TTS provide
spoken input/output; recognition quality and installed voices depend on the device.

## Activate the free trial

1. Create a Gemini API key in https://aistudio.google.com/api-keys using an eligible
   **free-tier project without paid billing**. Provider eligibility and limits vary.
2. In the connected Supabase project's **Edge Functions → Secrets**, add
   `GEMINI_API_KEY`. Do not put it in Flutter `.env`, source code, chat, or Git.
3. Optionally set `GEMINI_ASSISTANT_MODEL=gemini-3.8-flash` (the default). Confirm
   the selected model remains available on your project's free tier. The app
   cannot determine billing status; using a billed API key can incur charges.
4. Apply `supabase/migrations/058_assistant_request_budget.sql` to that project.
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

No cloud request was tested against a live Gemini account without a configured
key. Check real Arabic speech, database policies, product availability and model
quality on a phone before rollout.

## Scope and privacy

- Read-only product search/details. Customer: published products in approved
  shops. Shop: its own products. Admin: platform products, excluding deleted rows.
- No arbitrary SQL, account changes, order mutations, customer profiles,
  addresses, contact details, sales reports or payment data are model tools.
- Free-tier Gemini may use submitted content to improve Google services.
  The UI discloses this. Do not enter personal/confidential information.
  Email/phone-pattern redaction is best effort, not a general PII detector.
- Only an allowlist of public product facts goes to the provider. Non-public
  product facts are sent directly to the authorized app, rendered and spoken
  locally. These locally appended facts are excluded from cloud history.
  The model cannot compare or reason about withheld private facts.
- Chat history is memory-only, bounded to recent turns, cleared on reset/account
  change, and never stored in this function. Provider retention is governed by
  https://ai.google.dev/gemini-api/terms.
- 30 requests per user per UTC day, at least 3 seconds between attempts. The
  database counter is atomic across function instances. Each request can make
  at most four model calls, with at most three tools in each response.
- Provider 429, missing keys, invalid sessions, timeouts and setup failures have
  explicit errors. No paid fallback or automatic retry storm.
- Existing local implementation is retained for an explicit
  `--dart-define=ASSISTANT_MODE=local` build. It is not a cloud error fallback.

## Tests

```sh
node --test supabase/functions/assistant-chat/core.test.mjs
flutter test test/core/ai/assistant_cloud_controller_test.dart
```

Offline tests verify session/role scope, RLS headers, private-field suppression,
history, tool signatures, quotas, and client speech/cancellation behavior. They do
not replace live RLS tests or a real Gemini/device conversation.
