# Isolated private company access pilot (Print Market)

Source-only candidate, default disabled; no real account, invitation, message, order, route,
payment, driver assignment, geocoding or notification. No personal email or Auth user ID
is committed to this repository.

## Access-only boundary

Separate `access-pilot` adapter requires all four explicit inputs: flag true, existing
TukTuk Supabase project reference and exact HTTPS URL, exact Admin HTTPS origin, approved
single company UUID. It uses a separate Auth storage key, existing Google OAuth and
server getUser (confirmed account, no anonymous actor). Dedicated context RPC returns
only id/project/name of that company and only for the active existing manager identity
AND active Empresa membership configured by the private policy. Admin permission alone
does not pass the company pilot. It never lists other companies; no generic company table
query, orders or operational RPCs. Invite claim is exact company, manager UID and token,
then existing canonical email/expiry/revocation/one-time audit logic. Pilot config is
private and defaults disabled; no seeded user or enabled policy.

The user sees the five company tabs only. Draft local visual exercise limited to 20
fictitious deliveries and a synthetic grid, no geocoding, no verified route, no real
quote acceptance or request creation. Local visual route status explicitly synthetic;
real verified-plan validation rejects it. History/Seguimiento/Entregas show honest empty
state or unsubmitted draft. No persisted business data. Sign-out clears draft and access.
The access pilot should not run customer/conductor/admin onboarding or grant native
project roles/licenses. Google OAuth relies on the existing project Auth behavior;
test the approved **existing** manager account only, do not use unregistered Google
accounts. Confirm redirect allowlist and existing sign-in behavior before activating.

## Activation sequence (not performed)

1. Verify exact existing manager email in private chat, canonical eligible confirmed Auth
   identity and current profile (read-only). Verify no unintended native project membership
   grant. No email is sent by this candidate. Never commit identity/email.
2. Read-only inspect current SQL access objects/permissions and base Auth/RLS function
   dependencies. No hosted isolated branch exists; no new branch or expense authorized.
   Disposable PostgreSQL 17 and synthetic browser tests validate isolated contract, not
   hosted parity or current full production native stack. Obtain explicit separate
   approval to activate **only** access after results; do not merge #546 wholesale.
3. Prepare dedicated minimal deployment PR from then-current main: baseline access SQL
   and access-pilot SQL (no orders, route proof, evidence, native dispatch, payout, map
   adapter, or global onboarding changes). The standalone route, root auth-provider
   exemption, and UI adapter remain disabled until explicitly configured. Because manager
   already has a confirmed existing Auth/profile, avoid new account and global onboarding
   mutations. Recheck existing onboarding path as a deployment gate.
4. Within separately authorized access activation only, use authenticated admin with
   existing `members.manage` permission (never spoof JWT or pass service key to browser).
   a. Create actual company with `tuktuk_company_save_contract(project_uuid,NULL,'Print Market',250,1500,300000)`,
      retain returned company UUID privately. These are contractual fields only; the
      price-preview RPC is explicitly revoked in access-only phase since daily helper
      adjudication is not yet available.
   b. `tuktuk_company_prepare_access_pilot(company_uuid,manager_exact_email)` resolves
      only an existing confirmed, nonanonymous, unbanned canonical identity, with no
      native project membership. It creates one disabled private policy; repeat exact
      manager is idempotent, replacing another manager fails closed.
   c. `tuktuk_company_invite(company_uuid,manager_exact_email,48)` only after explicit
      invitation authorization. Returns private one-time UUID, does not itself send email.
      Verify inactive membership and expiry. No actual message until user authorizes
      delivery; never log, upload or publish raw token.
   d. `tuktuk_company_set_access_pilot_enabled(company_uuid,true)` only after confirmed
      tenant scope/identity, permitted invite or active membership and deployment gate;
      refuses if prerequisites absent. User uses private link
      `https://admin.vrixora.com/empresas?invitacion=<private token>`, which strips token
      from address and holds it temporarily in isolated session storage. Manager can
      claim once using existing verified Google account. No project role/license grant.
5. Enable exact build flags only after owner approves access and prior checks pass:
   `VITE_EMPRESAS_ACCESS_PILOT_ENABLED=true`, `VITE_EMPRESAS_ACCESS_PILOT_PROJECT_REF=<existing TukTuk Supabase ref>`,
   `VITE_EMPRESAS_ACCESS_PILOT_COMPANY_ID=<approved UUID>`; existing publishable Supabase
   URL/key, no manager email or secret configured. Allowlist exact OAuth redirect
   `https://admin.vrixora.com/empresas` if absent. Do not change Google/Auth policy or
   existing login redirects globally. Manager uses approved existing Google account and claims invite.
   Validate from actual portal: wrong identity, no invite, wrong company and revoked
   membership reveal no tenant content; manager sees only Print Market and all five tabs,
   can run local synthetic draft; no real operations. Check ordinary admin auth untouched,
   no native project role/license or operational resources created. Rollback: authenticated admin calls
   `tuktuk_company_set_access_pilot_enabled(company_uuid,false)` (works even if invite
   expired), optionally `tuktuk_company_revoke_invite` and `tuktuk_company_revoke_member`
   for that company only; set flag false and republish UI. Existing records and normal
   platform access remain unchanged. Do not alter any existing
   native career data.
6. Real logistics is a separate later phase: actual map proof, verified quote native
   dispatch, evidence and settlement remain behind #546 blockers; this access pilot
   is deliberately not a bridge to them.

No credentials, private tokens or manager email are specified here.
