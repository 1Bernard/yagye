# ADR-0011: Bearer Token Auth with Mode-Aware API Keys

**Date:** 2026-08-18
**Status:** Accepted

---

## Context

A payment platform serves three distinct operational modes (`YagyeCore.Shared.Types.YagyeMode`):

- **Simulation (`:simulation`)** — safe for development and integration testing against `yagye_simulator`; enabled immediately on merchant registration
- **Sandbox (`:sandbox`)** — testing against external provider sandbox APIs; requires an explicit sandbox mode grant in `merchant_modes`
- **Live (`:live`)** — production; real money, real consequences; unlocked only after Tier-3 KYB approval grants `:live` in `merchant_modes`

A naive single-key model has a critical failure mode: test code accidentally
hits the live API. This has caused real financial incidents at other payment
providers. The key design must make this mistake structurally impossible.

Additionally, publishable keys (used client-side, in browser JavaScript or
mobile apps) must never grant the same capabilities as secret keys (used
server-side, never exposed to end users).

Stripe's model — test/live key pairs, publishable/secret distinction — is the
dominant pattern in payments and carries an existing mental model for integrating
developers.

---

## Decision

API keys (`YagyeCore.Merchants.Schemas.ApiKey`) have five properties that together define their capabilities:

| Property | Values | Purpose |
|----------|--------|---------|
| `kind` | `"secret"` \| `"publishable"` | What operations the key can perform |
| `mode` | `:simulation` \| `:sandbox` \| `:live` | Which environment the key targets |
| `scopes` | `["*"]` or `["resource:action", …]` | Fine-grained permission set checked by `YagyeCoreWeb.Plugs.Authorize` |
| `key_prefix` | First 24 chars of raw key | O(1) database lookup index |
| `secret_hash` | SHA-256 hex digest (`nil` for publishable keys) | Constant-time credential verification for secret keys |

**Key structure (`Merchants.generate_key_material/2`):**

```
Secret key (52 chars):
  ysk_{test|live}_{32-random-bytes-base64}   ← raw token (shown once on creation)
  ├── public_id:   key_<uuid7>               ← external identifier for key management
  ├── key_prefix:  String.slice(raw, 0, 24)  ← stored, indexed for O(1) lookup
  └── secret_hash: sha256_hex(raw)           ← stored, never logged

Publishable key (24 chars):
  ypk_{test|live}_{15-random-chars}          ← raw token (24 chars total)
  ├── public_id:   key_<uuid7>
  ├── key_prefix:  raw (full 24-char key)    ← whole key is the prefix
  └── secret_hash: nil
```

Because secret keys carry 256 bits of cryptographic entropy (`:crypto.strong_rand_bytes(32)`),
brute-force attacks are computationally infeasible; SHA-256 + `Plug.Crypto.secure_compare/2`
provides constant-time verification without adding Argon2's 100–300ms per-request latency penalty
to every API call.

**Authentication flow** (`YagyeCoreWeb.Plugs.Authenticate` → `Merchants.authenticate/1`):

1. Read `Authorization: Bearer <token>` header (or fallback `X-API-Key: <token>`).
2. Slice the first 24 characters (`String.slice(raw_key, 0, 24)`) as `key_prefix` and precompute `sha256_hex(raw_key)` (computed unconditionally so miss paths take the same time as hit paths).
3. Query `api_keys` where `key_prefix == ^key_prefix`, `revoked_at IS NULL`, and `expires_at IS NULL OR expires_at > now()`, preloading `:merchant`.
4. Verify credentials in constant time via `Plug.Crypto.secure_compare/2`:
   - For `"secret"` keys: compare `computed_hash` against `api_key.secret_hash`.
   - For `"publishable"` keys: compare `raw_key` against `api_key.key_prefix`.
5. On success:
   - Enqueue `ApiKeyUsageWorker` asynchronously via Oban to update `last_used_at` and emit `api_key.used`.
   - Set `Logger.metadata(merchant_code: merchant.public_id, mode: api_key.mode)`.
   - Assign `:api_key`, `:merchant_id`, `:merchant_code`, and `:mode` on `conn.assigns`.

**Mode enforcement** (`YagyeCoreWeb.Plugs.VerifyMode`):

Runs immediately after `Authenticate` in the `:v1` pipeline and verifies that the merchant has been granted the mode their API key targets in `merchant_modes`:
- `:simulation` — always allowed.
- `:sandbox` — checks `Merchants.sandbox_mode_enabled?(merchant_id)`; halts with `403 sandbox_mode_not_enabled` if not granted.
- `:live` — checks `Merchants.live_mode_enabled?(merchant_id)`; halts with `403 live_mode_not_enabled` if the merchant has not completed KYB approval.

**Scope & kind authorization** (`YagyeCoreWeb.Plugs.Authorize`):

Applied at the controller/action level (e.g. `plug Authorize, scope: "payments:write", kind: :secret`). Checks that `required_scope in api_key.scopes` (or `"*" in api_key.scopes`) and, when `kind: :secret` is specified, rejects `"publishable"` keys with `403 forbidden`.

**Key issuance** returns the raw token exactly once in the response body (and emits `api_key.issued` to `kafka:yagye.api_keys.v1`). The raw secret key is never stored or returned again; lost keys must be revoked (`api_key.revoked`) and reissued.

---

## Consequences

**Positive**
- Mode separation is structural, not procedural — a simulation key sets `conn.assigns.mode = :simulation` on every query/command, and a live key cannot be used unless the merchant has an active `:live` grant in `merchant_modes`.
- Precomputing SHA-256 + `Plug.Crypto.secure_compare/2` on 256-bit random tokens delivers sub-millisecond authentication with constant-time protection against prefix-enumeration and timing attacks.
- The 24-character `key_prefix` lookup avoids full-table scans on every authenticated request while visually encoding key type and environment (`ysk_test_…`, `ysk_live_…`, `ypk_test_…`, `ypk_live_…`).
- One-time raw token display follows industry practice (Stripe, Braintree) and prevents credential sprawl in logs and dashboards.

**Negative / Trade-offs**
- Publishable keys require a separate trust boundary at the client layer. A publishable key in browser JavaScript can be read by anyone who inspects the page — controller actions that mutate sensitive state must enforce `kind: :secret` via `YagyeCoreWeb.Plugs.Authorize`.
- The `["*"]` wildcard scope grants full access across all resources. It must be restricted to full-access merchant secret keys or internal bootstrap tooling and validated in the issuance flow.
