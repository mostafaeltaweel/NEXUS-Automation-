# NEXUS Platform Integration Guide

**Status:** Cloud-only implementation guide draft. No platform connection, secret, webhook, or function has been changed or deployed.  
**Checked:** 2026-11-28  
**Related design:** [Phase 2/3 Security, Commission, and Targets Design](PHASE2_3_SECURITY_COMMISSION_DESIGN.md)

## 1. What Can Run for Free

| Platform | Current fit for NEXUS | Important limit |
|---|---|---|
| Appsmith Cloud | Free plan currently allows up to five workspace users. The previously stated one-employee V1 fits. | Count the builder and demo/test members too. Private app embedding is not needed for this internal portal. |
| Supabase Free | Works for a demo/pilot within quotas; Edge Functions are available. | 500,000 Edge Function calls/month, two active projects, and low-activity projects can pause after a week. No uptime guarantee. |
| n8n Cloud | Can be used during the current Cloud trial for a prototype. | Trial is 14 days and currently 1,000 workflow executions; n8n Cloud has no ongoing free plan. Community Edition is free only when self-hosted on a continuously available host. |
| Chatwoot Cloud | Facebook/Telegram can be connected to the inbox, as they already are. | Current Chatwoot Cloud Free accounts may not have API/webhook access. Chatwoot announced in July 2026 that new Free accounts do not get these features. Check the account plan before planning automatic synchronization. |

**Conclusion:** A working integration is technically possible, but an always-on, permanently free, cloud-hosted integration across all four current plans cannot be promised. If Chatwoot webhooks are blocked, automatic CRM sync is blocked until the account has an eligible plan or Chatwoot is self-hosted. If n8n Cloud trial ends, workflows must move to a paid plan, a self-hosted Community instance, or Supabase Edge Functions.

## 2. Proposed Connection Map

```text
Facebook / Telegram
        │ already connected by the Owner
        ▼
Chatwoot inbox
        │ signed webhook (inbound events only)
        ▼
Supabase Edge Function: verify signature, reject stale events, deduplicate
        ├──► integration_events (durable event record / processing status)
        └──► n8n Webhook Trigger (approved internal workflow only)
                    │
                    └──► narrow Edge Function/RPC for permitted CRM actions

Employee browser ──► Appsmith ── user Supabase Auth JWT ──► Supabase Data API + RLS
```

- Supabase remains the CRM source of truth. Chatwoot remains the inbox. Appsmith is the internal UI. n8n handles only approved automation.
- Chatwoot webhook signature validation happens before an event is trusted. The Supabase Edge Function is the public receiver; Chatwoot does not receive a Supabase key.
- The receiver stores an event ID in the existing `integration_events` table and uses its provider/account/event uniqueness rule to make retries idempotent. Store sanitized event metadata, not full message bodies or secrets.
- The receiver can forward a sanitized accepted event to an n8n production webhook using a separate shared credential. n8n must not receive the Supabase `service_role`/secret key. If n8n needs a database change, expose only the specific approved action through a restricted RPC or Edge Function.
- V1 remains inbound/internal: do not send automated customer messages from n8n or Appsmith. Do not connect live Facebook/Telegram messages to the synthetic demo database; test with synthetic payloads or a dedicated test inbox.

## 3. Appsmith to Supabase — Employee JWT

This uses Appsmith's generic REST API datasource and Supabase Auth. It requires an Appsmith sign-in plus a separate Supabase employee sign-in; no shared database login is used.

1. In Supabase Auth, create an Auth user for the Owner and link its `auth.users.id` to the matching `employees.auth_user_id`. Keep public sign-up disabled.
2. In Appsmith, create REST queries against `https://<project-ref>.supabase.co`. Use the Supabase **publishable** key in the `apikey` header. Never use the `service_role`/secret key in Appsmith.
3. Create a login query to `POST /auth/v1/token?grant_type=password` with the employee's email and password. Read the returned `access_token` and `refresh_token` into Appsmith session state only (`storeValue(key, value, false)`).
4. On each Supabase Data API or RPC query, set query-level headers: `apikey: <publishable key>` and `Authorization: Bearer <current access token>`. Use query-level dynamic headers; Appsmith's Authenticated API datasource configuration does not evaluate dynamic bindings.
5. Create a refresh query to `POST /auth/v1/token?grant_type=refresh_token`. On an expired-token response, refresh once, replace the session tokens, then retry the original query once. Do not persist the refresh token between browser sessions. On logout, call Supabase Auth logout and clear Appsmith session state.
6. Test that refreshing an expired token keeps the same Supabase user identity and that the JWT's `sub` resolves through `employees.auth_user_id`. Then test that the user cannot read another employee's rows.

**Token caveat:** Appsmith session state is browser-visible; it is not an encrypted vault and cannot protect a token from malicious client-side JavaScript. Session-only storage reduces persistence but does not make the token secret from the signed-in user. RLS remains the authorization boundary. Build this login/refresh spike with synthetic users before the nine pages. If this exposure model is unacceptable, use a server-side session/BFF or a different frontend.

## 4. Chatwoot to Supabase and n8n

### Account preflight

1. In Chatwoot, check the account plan and whether **Settings → Integrations → Webhooks** is available. Confirm API/webhook access in the account itself; connected inboxes alone do not confirm it.
2. In n8n, confirm the Cloud trial is active. The n8n public management API is not needed for a normal Webhook Trigger workflow, but the Cloud trial's execution limit and end date still apply.
3. If either webhook capability is unavailable, stop here. Do not build a UI workaround that exposes private credentials. Choose a supported Chatwoot plan/self-hosted Chatwoot, or keep the CRM entry manual. For ongoing zero-cost use, plan to move n8n logic to Supabase Edge Functions or provide an always-on self-hosted n8n host.

### Configure the event path after design approval

1. In Supabase Dashboard, open **Edge Functions → Deploy a new function → Via Editor**. The dashboard editor can create, edit, deploy, and test a function without installing the CLI. Keep a source copy in this repository because dashboard edits do not provide Git version control or rollbacks.
2. Create a function endpoint named `chatwoot-inbound` (name is proposed, not deployed). Configure it as a provider webhook endpoint without Supabase JWT verification; inside the handler, verify Chatwoot's HMAC-SHA256 signature against the raw request body and timestamp, compare signatures in constant time, and reject stale requests.
3. In **Edge Functions → Secrets**, add the Chatwoot webhook secret. Add the n8n production webhook URL and a new random relay secret as separate function secrets. Do not put values in this repository, Appsmith JavaScript, or a screenshot.
4. In n8n, create a workflow with a **Webhook Trigger** using Header Auth and the relay secret. Add a filter for supported events and ensure `message_type = incoming` before any CRM action. Return success only after the workflow has accepted the event.
5. In Chatwoot, create a webhook for only the required events, initially `conversation_created`, `conversation_updated`, and `message_created`, pointing to the Supabase Edge Function URL. Save the Chatwoot signing secret only in Supabase Function Secrets.
6. The Edge Function validates and records the event in `integration_events`, then forwards only sanitized event metadata to n8n. Use `X-Chatwoot-Delivery` when present as the external event ID; otherwise use a stable provider/account/event identifier. Retries must not create duplicate CRM records.
7. Keep V1 automations internal. Do not call Chatwoot send-message APIs, Messenger, or Telegram from these workflows. If n8n needs to change CRM data, call one restricted Supabase action endpoint; never connect using a broad privileged credential.

## 5. Test and Release Order

1. First use synthetic request payloads and synthetic employees in a Development environment. Do not use real Facebook/Telegram customers for tests.
2. Verify one valid signed event is recorded once, duplicate delivery does not duplicate work, invalid/stale signatures are rejected, and a failed n8n handoff can be retried.
3. Verify the n8n execution contains no Supabase secret/service-role credential and has no enabled outbound messaging node.
4. Verify Appsmith's Owner/Agent/Manager/Support test accounts against the RLS test plan in the design document. Include the Support restricted view's required grants and its assigned-record RLS policy.
5. Apply the database migration to Development and pass the database/RLS tests before building or connecting the Appsmith pages.
6. Only after the Owner approves the business decisions and account plan checks should live inbox events be pointed at the NEXUS Development/production endpoint.

## 6. Platform Documentation

- [Appsmith Free plan and user limits](https://www.appsmith.com/pricing)
- [Appsmith REST API headers](https://docs.appsmith.com/connect-data/reference/rest-api)
- [Appsmith session storage and `storeValue`](https://docs.appsmith.com/reference/appsmith-framework/widget-actions/store-value)
- [Appsmith client-side security guidance](https://docs.appsmith.com/product/security)
- [Chatwoot webhook configuration and signatures](https://app.chatwoot.com/hc/user-guide/articles/1677693021-how-to-use-webhooks)
- [Chatwoot Cloud API and webhook plan change](https://www.chatwoot.com/blog/updating-api-and-webhook-access-on-chatwoot-cloud)
- [n8n Cloud trial status](https://support.n8n.io/article/how-do-i-cancel-my-trial)
- [Supabase Edge Functions Dashboard quickstart](https://supabase.com/docs/guides/functions/quickstart-dashboard)
- [Supabase Edge Function secrets](https://supabase.com/docs/guides/functions/secrets)
- [Supabase Edge Function limits](https://supabase.com/docs/guides/functions/limits)
- [Supabase Free project pausing](https://supabase.com/docs/guides/platform/free-project-pausing)
