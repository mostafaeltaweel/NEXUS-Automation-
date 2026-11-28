# Appsmith Supabase Auth Spike

**Purpose:** Validate the agreed login/session flow before building the nine employee pages.  
**Status:** A runbook only; Appsmith was not opened or changed in this session. Do not execute until Phase 2 migrations have been applied to the confirmed Development project.

## Security boundaries

- Appsmith workspace login controls who can open the app; Supabase Auth identifies the CRM employee.
- Use the Supabase publishable key (`anon` key in older dashboards) plus the signed-in user's JWT. Never use `service_role`, a database password, or a shared privileged database login in Appsmith.
- The JWT is visible to the signed-in browser user and passes through Appsmith's API server. RLS limits its access to that employee's role and assignment scope.
- Set regular workspace members to **Viewer**. Limit Developer access to trusted builders.

## Prototype steps

1. In the private `nxuse` workspace, create a small, temporary application named `NEXUS Auth Spike`. Do not build the operational pages yet.
2. Create one synthetic Supabase Auth Owner account in the confirmed Development project and link its Auth UID to the demo Owner row using the SQL in `PHASE2_DEPLOYMENT_AND_TEST_GUIDE.md`.
3. Add the Supabase project URL and publishable key to the prototype's request configuration. They are not database passwords; do not add a service/secret key.
4. Create an Auth API request:

   ```http
   POST {{SUPABASE_URL}}/auth/v1/token?grant_type=password
   apikey: {{SUPABASE_PUBLISHABLE_KEY}}
   Content-Type: application/json

   { "email": "<synthetic-owner-email>", "password": "<entered-at-runtime>" }
   ```

   Do not save the password in the app, query parameters, a widget, or the repository.

5. On successful login, store `access_token`, `refresh_token`, `expires_at`, and the minimal employee ID/role in one session object using `storeValue("nexusSession", value, false)`. Confirm `persist=false` in the editor and verify tokens are absent from persistent local storage.
6. Create one Supabase REST query against an RLS-protected table or view. Send:

   ```http
   apikey: {{SUPABASE_PUBLISHABLE_KEY}}
   Authorization: Bearer {{appsmith.store.nexusSession.access_token}}
   ```

   Bind headers on the individual REST query. Do not place the JWT in the shared datasource's saved authentication credentials.

7. Implement refresh in one JSObject. When one request receives 401 or `expires_at` is within 60 seconds, all callers must await the same in-progress refresh request:

   ```http
   POST {{SUPABASE_URL}}/auth/v1/token?grant_type=refresh_token
   apikey: {{SUPABASE_PUBLISHABLE_KEY}}
   Content-Type: application/json

   { "refresh_token": "<volatile session value>" }
   ```

   Replace both tokens in volatile state, then retry that failed data request at most once. If refresh fails, clear the session and return to login. Never log token values.

8. Logout clears the Appsmith session and calls `POST {{SUPABASE_URL}}/auth/v1/logout` with the current access token. A page reload intentionally requires a new login.

## Acceptance checklist — run later, not now

- [ ] Owner login succeeds and an RLS-scoped query returns data.
- [ ] Refreshing the page removes the volatile token state and requires login.
- [ ] An expired access token causes exactly one serialized refresh, then one query retry.
- [ ] Several simultaneous 401 responses share one refresh request.
- [ ] An invalid refresh token clears the session without a retry loop.
- [ ] Logout clears both tokens and the old token no longer authorizes a query.
- [ ] Tokens are absent from localStorage, URLs, logs, widgets, and Appsmith saved datasource credentials.
- [ ] A synthetic Agent cannot read a peer's rows even when a REST query is called directly.

Record observed outcomes and screenshots after the user runs this spike. Do not claim the flow is verified before that evidence exists.
