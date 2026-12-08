# Zindivo Cloudflare meal analysis

Existing Worker: https://zindivo-api.unsoyumit.workers.dev
Firebase project: zindivo-78df1

## Dashboard deployment

1. Open Storage & databases → D1 → zindivo-db → Console. Execute schema.sql.
2. Open Workers & Pages → zindivo-api → Edit code. Replace worker.js with all of worker.mjs and Deploy.
3. Preserve the DB binding and OPENAI_API_KEY secret. No API key belongs in source code.
4. GET / returns service/version without invoking OpenAI. POST /v1/meal-analysis without a bearer token must return 401.
5. Test actual analysis from an authenticated iOS client after UI integration. This uses OpenAI credit.

## Contract

POST /v1/meal-analysis, Authorization: Bearer <Firebase ID token>.
JSON is either {"text":"..."} OR {"image":"data:image/jpeg;base64,..."}.
Photos must be compressed JPEG; body limit 3 MB, text 2000 characters.
Result: clarification, foods (portion grams and nutrients per100g), source=ai_estimate, remaining.
Clarification must be resolved before saving. AI estimates require user review.

## Quota and privacy

10 authenticated attempts per user per UTC day. Atomic SQL reservation before upstream request.
Failed upstream attempts count to bound repeated spending; no automatic retry.
Only verified Apple/Google Firebase tokens accepted. Verification checks signature, issuer, audience, expiry and auth time.
D1 stores only UID/day/count, not food text or images. OpenAI store=false; this does not override provider abuse-monitoring retention.
No request body/token logging. Firebase token revocation/deleted-user checks are not implemented; existing ID tokens can remain valid until expiry.
No app-integrity attestation or global spending circuit breaker yet; per-user quota is not a global budget cap.
The model is gpt-4.1-mini, low image detail, 1800 output token maximum.

## Local verification

node --test worker.test.mjs
SQL schema and conditional upsert also tested using Python sqlite3.

## iOS

CloudMealService.swift implements the authenticated HTTPS transport.
MealEntryView offers an explicit AI fallback. CloudMealAnalysisView accepts text OR a photo, discloses upload, previews estimates and returns editable portions without saving automatically. No local photo classifier or free-text catalog parser has been added yet. Photo input currently uses photo-library selection, including previously taken camera photos.
Legacy MealAnalysisService and AIService still reference the old local backend and are not part of this new route.
