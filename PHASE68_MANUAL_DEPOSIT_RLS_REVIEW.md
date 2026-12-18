# SmartTrade Phase 68 — Manual Crypto Deposit RLS and Admin Workflow Review

**Review scope.** This review covers `manual-deposits.sql`, `deposit.html`, `admin-deposits.html`, and the shared `support_is_admin()` implementation in `support-chat.sql`. The review is static; it does not connect to the live Supabase project or execute database assertions.

## Executive conclusion

The manual crypto deposit workflow has a sound high-level safety boundary: administrative review is protected by `support_is_admin()`, the review functions are `SECURITY DEFINER`, anonymous execution is revoked, and the review RPC does not credit a trading balance. The design is therefore **not an unrestricted money-movement path in its current release**.

The database controls are not sufficiently restrictive for a production financial workflow. The most important defect is that the client insert policy validates only `client_id = auth.uid()`. An authenticated client can submit a row whose `status` is already `approved` and can populate review-controlled fields such as `verified_amount`, `reviewed_by`, `reviewed_at`, and `review_note`. The client cannot currently convert that row into spendable funds because no crediting path exists, but any later balance or reporting logic that trusts `status = 'approved'` could turn this into a serious authorization flaw.

The second major issue is that ordinary authenticated users retain a direct update path if table privileges permit it, because the policy allows any update by an administrator and the workflow does not explicitly revoke direct table mutation in favor of the review RPC. Admin users are trusted, but the intended design is RPC-only review with immutable client submissions and a complete audit trail.

**Overall rating: Needs remediation before any real-money ledger, balance crediting, withdrawal, or settlement feature is enabled.**

## Findings summary

| ID | Severity | Area | Finding | Current impact |
|---|---|---|---|---|
| F-01 | High | Client insert RLS | Client inserts constrain only `client_id`; review fields and initial status are client-controlled. | A client can create a self-approved or misleading deposit record. No balance is credited today, but downstream approval consumers could be compromised. |
| F-02 | High | Direct table mutation | The schema creates an administrator update policy but does not make the review RPC the only mutation path. | Direct admin updates can bypass event creation and field-level workflow validation. |
| F-03 | Medium | Evidence retention | Clients may delete their own deposit-proof objects after submission. | Submitted evidence can disappear before review or reconciliation. |
| F-04 | Medium | Workflow invariants | The RPC permits arbitrary status changes and does not validate confirmation/amount ranges or status-field consistency. | Review state can regress, and contradictory records can be created. |
| F-05 | Medium | Deposit snapshot integrity | `asset`, `network`, and `deposit_address` are free-text client insert values and are not validated against an active route. | A submission can claim a route different from the address shown by the platform. |
| F-06 | Low | Client history defect | `deposit.html` renders `d.sent_at` but does not select `sent_at` in `loadHistory()`. | History displays submission time instead of the required sent time, or displays an invalid date fallback. |
| F-07 | Low | Cross-chain TxID uniqueness | `unique(txid)` is global rather than scoped to asset/network. | A technically valid identical hash value on another network could be rejected. |

## Controls that are working as intended

### Admin authorization

`support_is_admin()` checks membership in `public.support_admins` using the authenticated user ID. The function is `SECURITY DEFINER`, uses `set search_path = public`, and is executable only by `authenticated`. Both the admin page and the review RPC perform an administrator check. The RPC repeats the check inside the database, so hiding the admin page is not the security boundary.

### RPC execution boundary

`admin_list_crypto_deposits()` and `admin_review_crypto_deposit()` are exposed to authenticated users but revoke execution from `public`, `anon`, and `authenticated` before granting it back to `authenticated`. The functions independently check administrator status. The review function records `reviewed_by`, `reviewed_at`, the decision, a bounded note, and a review event.

### Row-level ownership

The client select policy limits ordinary users to rows where `client_id = auth.uid()`. The client insert policy does require the inserted `client_id` to equal the authenticated user. Admins can view all deposits through the select policy. Review events are readable only by administrators, and event inserts require `admin_user_id = auth.uid()`.

### Storage path isolation

The private `deposit-proofs` bucket is configured with a 5 MB limit and image MIME allowlisting. Uploads require the first path segment to equal the authenticated user ID. Admins can view proofs through the select policy, and the admin UI generates a one-hour signed URL. No service-role key is present in the browser workflow.

### No current balance credit

The approval RPC only changes the deposit record and inserts an event. It does not insert into a ledger, update an account balance, or authorize a withdrawal. This is an important protective boundary and should remain until an independently designed ledger and reconciliation process exists.

## Detailed findings and remediation

### F-01 — Client-controlled review fields and status

The current policy is effectively:

```sql
create policy "clients can submit deposits" on public.crypto_deposits
for insert to authenticated
with check (client_id = auth.uid());
```

Because the table permits the client to provide all other insertable columns, a client can set `status = 'approved'`, choose a positive `verified_amount`, set `reviewed_by` to another user ID, and provide review timestamps or notes. The table check constraint accepts `approved`; it does not require the review fields to be populated by an administrator.

**Recommended fix.** Revoke direct table insert from the browser role and expose a client submission RPC that derives `client_id`, `status`, `submitted_at`, and review fields from the server context. If direct insert must remain temporarily, add an insert policy that requires `status = 'pending'`, `reviewed_by is null`, `reviewed_at is null`, `verified_amount is null`, `verified_confirmations is null`, and `review_note is null`, while also validating the route against `deposit_addresses`.

The stronger design is RPC-only submission because it prevents clients from supplying server-owned timestamps and future columns that may be added later.

### F-02 — Direct administrator update bypasses the audit event

The policy below permits administrators to update any column on `crypto_deposits`:

```sql
create policy "admins can update deposits" on public.crypto_deposits
for update to authenticated
using (public.support_is_admin())
with check (public.support_is_admin());
```

An administrator can therefore modify a row directly without invoking `admin_review_crypto_deposit()`, without inserting a corresponding `deposit_review_events` record, and without the RPC’s approval amount check. Direct table updates may also be available to a compromised authenticated admin session or an accidentally misused client call.

**Recommended fix.** Revoke direct `insert`, `update`, and `delete` privileges on `crypto_deposits` from `authenticated` and grant only the required `select` privilege. Add a narrowly scoped client submission RPC and retain the admin review RPC as the only mutation path. If direct admin updates are retained for operational reasons, add database triggers that reject changes to review-controlled fields unless they occur through a controlled context and always append an audit event.

### F-03 — Client deletion of submitted evidence

The storage policy allows a client to delete any object whose first path segment is the client’s user ID. The client deposit page does not expose a delete button, but the policy itself permits a direct storage API delete call after submission.

**Recommended fix.** Remove the client delete policy, or restrict deletion to an explicit pre-submission state that is not represented by the current storage model. Prefer retaining submitted proofs for the configured retention period. Administrative deletion should be a separately authorized, audited operation rather than a generic storage delete permission.

### F-04 — Missing workflow invariants

`admin_review_crypto_deposit()` accepts all four statuses and does not enforce a transition matrix. It can move an approved record back to pending, or a rejected record to approved, without requiring a reason for rejection or recording the previous state in the event metadata. It also accepts negative confirmation counts and negative verified amounts for non-approved statuses. Existing verified values are retained when a later non-approved decision is made.

**Recommended fix.** Enforce the following database invariants:

| Field or transition | Recommended rule |
|---|---|
| `verified_amount` | Null or greater than zero. |
| `verified_confirmations` | Null or zero or greater. |
| `approved` | Requires positive `verified_amount`, non-negative confirmations, and a non-empty verification note. |
| `rejected` | Requires a non-empty rejection note. |
| Status transition | Define allowed transitions, such as `pending -> under_review -> approved/rejected`; require an explicit override RPC for reopening. |
| Review event | Store previous status, new status, reviewer, verified values, and decision reason. |
| Review timestamps | Clear or preserve fields according to a documented state model; do not leave contradictory approval fields on rejected rows. |

### F-05 — Route and address snapshot integrity

The client correctly loads active routes and submits the selected route’s address, but the database does not enforce that `asset`, `network`, and `deposit_address` correspond to a configured route. A modified client can submit arbitrary values. This does not change the actual blockchain destination, but it degrades the reliability of the review record and can mislead operators.

**Recommended fix.** In the server-side submission RPC, look up the active `deposit_addresses` row by asset and network and copy its address into the deposit record. Do not accept `deposit_address` from the browser. Consider storing `deposit_address_id` as a foreign key and retaining the address as an immutable snapshot for historical accuracy.

### F-06 — Client history query does not select `sent_at`

The page queries:

```javascript
.select('asset,network,amount,txid,status,submitted_at,verified_amount,review_note')
```

but later renders `d.sent_at`. The query should include `sent_at`, or the rendering should intentionally use `submitted_at`. This is a presentation defect rather than an authorization defect, but sent-time accuracy is relevant to transaction review.

### F-07 — Global TxID uniqueness

The table defines `unique(txid)`. Transaction identifiers are generally unique within a chain, but the safest model is to scope uniqueness to the asset/network pair, for example `unique(network, txid)` or a normalized chain identifier plus TxID. The exact constraint should follow the supported blockchain semantics and normalization rules.

## Recommended target policy model

A hardened target model should use the following separation:

| Operation | Browser role | Database boundary |
|---|---|---|
| View active deposit routes | Allowed | Select policy for authenticated users; only active rows exposed to clients. |
| Submit deposit | RPC only | Server derives client ID, pending status, timestamps, route address, and null review fields. |
| View own deposits | Allowed | Select policy constrained by `client_id = auth.uid()`. |
| View all deposits | RPC only | Admin-only SECURITY DEFINER function. |
| Review deposit | RPC only | Admin-only function with transition and value validation plus event insertion. |
| Upload proof | Allowed | Private bucket; path must begin with the authenticated user ID; MIME and size limits enforced. |
| Delete proof | Not allowed for clients | Audited administrator retention/deletion operation only. |
| Credit balance | Not part of this phase | Separate ledger service/RPC with idempotency, reconciliation, authorization, and audit controls. |

## Verification plan after remediation

The SQL changes should be validated in a non-production Supabase project with separate client and administrator test users. The test suite should confirm that a client cannot insert an approved row, set review fields, choose another client ID, write review events, update a deposit, delete a submitted proof, or read another client’s deposit. It should confirm that an administrator can list and review deposits only through the intended functions, that every review creates exactly one event, and that invalid status transitions and values fail atomically.

The deployment should also include a privilege audit using `information_schema.role_table_grants`, `information_schema.role_routine_grants`, and the active RLS policies. The audit should verify that no browser role has a service-role credential and that no future ledger or balance function trusts a client-supplied `status` without an independently recorded administrative review event.

## Final assessment

The workflow is appropriate as a **manual verification queue for a paper/demo platform** because approval does not currently move funds. It is not ready to serve as the authorization foundation for real-money deposits. Remediate F-01 and F-02 before adding any balance-crediting or withdrawal path. Remediate F-03 through F-07 before treating the workflow as an auditable financial operations system.

## References

[1]: manual-deposits.sql "SmartTrade Phase 67 manual crypto deposit schema and policies"
[2]: deposit.html "SmartTrade client deposit submission page"
[3]: admin-deposits.html "SmartTrade administrator deposit review page"
[4]: support-chat.sql "SmartTrade support administrator authorization function"
[5]: PHASE67_MANUAL_CRYPTO_DEPOSIT_AUDIT.md "SmartTrade Phase 67 manual crypto deposit audit"