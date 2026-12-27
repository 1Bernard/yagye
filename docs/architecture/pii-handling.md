# PII Handling

**Last updated:** 2026-12-25

This document catalogues all personally identifiable information in Yagye's system, where it lives, what technique protects it, and how the right-to-erasure obligation is fulfilled without breaking the immutable financial record.

---

## What counts as PII in this system

| Category | Fields | Subjects |
|---|---|---|
| Customer identity | name, email, phone/MSISDN, date of birth | End customers making payments |
| Merchant contact | owner name, email, phone, settlement MSISDN, settlement account number | Merchant principals |
| Beneficial owner identity | full name, DOB, nationality, national ID | UBOs/directors |
| MSA signatory | name, email, phone at time of signing | Person who accepted the merchant agreement |
| Cardholder name | name on card at payment time | Card payment customers |
| IP address | checkout and signing IPs | Customers and merchants |
| Ghana Post GPS address | digital address (AK-000-0000) | Merchant addresses |

**Not PII for this system's purposes:**
- Ghana Tax Identification Number (TIN) — public company identifier, stored in plain text on `merchants.tin`
- Merchant business legal name / trading name — commercial entity name, not a natural person
- API keys — secrets but not personal data; protected under `[SEC]` classification

---

## Two protection tiers: `[PII]` and `[SEC]`

The DBML schema uses two comment tags to annotate sensitive fields:

```
[PII]  personal data about a natural person → PII vault (crypto-shredding model)
[SEC]  secret/credential → Vault AES-256-GCM encryption
```

These require different protections. PII belongs to the data subject and must be erasable. Secrets are Yagye's own operational credentials and must be kept confidential but never erased.

---

## The PII vault (crypto-shredding)

The core tension: financial records (payments, ledger entries) are legally required to be immutable and kept for 7+ years. But Ghana's Data Protection Act and GDPR-equivalent obligations give data subjects a right to have their personal data erased.

**You cannot delete an MSISDN from an immutable payment record. But you can destroy the key that decrypts it.**

### How it works

```
pii_vault table:
  subject_ref  uuid PK   ← the only reference other tables hold
  kms_key_id   text      ← one KMS data key per subject
  ciphertext   bytea     ← encrypted blob: { name, email, msisdn, dob, ... }
  subject_kind text      ← customer | beneficial_owner | merchant_user
  erased_at    timestamptz ← null until key is destroyed
```

Every table that holds personal data stores a `subject_ref` UUID pointing to `pii_vault` instead of the PII fields directly:

```
payments.customer_subject_ref         → pii_vault
payment_mobile_money_details.msisdn_subject_ref → pii_vault
payment_card_details.cardholder_name_subject_ref → pii_vault
beneficial_owners.subject_ref         → pii_vault
checkout_sessions.customer_subject_ref → pii_vault
```

### Erasure (right-to-erasure / RTBF)

When a data subject requests erasure:

1. Destroy the `kms_key_id` data key in AWS KMS (key deletion is irreversible)
2. Set `pii_vault.erased_at = now()`
3. The `ciphertext` column still exists as bytes — but without the KMS key it is meaningless noise forever

The payment rows, ledger entries, and audit logs remain fully intact. They reference `subject_ref` — a UUID with no personal meaning once the key is gone. This satisfies both the financial record-keeping obligation and the erasure obligation simultaneously.

**This is deferred to P22+.** The `pii_vault` table and `subject_ref` columns are schema-ready now, but the write path (encrypt PII on ingest, populate `subject_ref`) and the `data_subject_requests` workflow are not yet implemented. Until then, PII fields in affected tables are plain text — a known gap to be closed before live data is onboarded.

---

## MSISDN protection: three layers

Mobile money MSISDN gets three distinct treatments because it appears in multiple contexts:

### 1. `msisdn_hash` — deterministic SHA-256 (for deduplication/analytics)

```elixir
# payments.ex
defp hash_msisdn(digits) do
  :crypto.hash(:sha256, digits) |> Base.encode16(case: :lower)
end
```

Stored on `payments.metadata["msisdn_hash"]` and `payment_mobile_money_details.msisdn_hash`. Used for velocity checks and analytics grouping — a consistent fingerprint that lets Yagye count how many payments came from one number without storing the number itself in those fields.

SHA-256 is not reversible. You can check "is this MSISDN the same as a known hash" but you cannot recover the number from the hash alone.

### 2. `msisdn_masked` — display format (for UI and logs)

```elixir
# account_verification.ex
defp mask_msisdn(msisdn) do
  # keeps first 3 and last 4 digits; masks the middle
  # 0241234567 → 024XXX4567
  "#{visible_prefix}#{masked}#{visible_suffix}"
end
```

Stored on `payment_mobile_money_details.msisdn_masked` and `account_verifications.account_masked`. This is what appears in the ops portal, in webhook payloads, and in the transaction UI. The pattern `024XXX4567` lets an operator verify "this is an MTN Ghana number" without exposing the full number.

### 3. `msisdn_subject_ref` → `pii_vault` (for the full number)

The full MSISDN, encrypted under the subject's KMS key, lives only in `pii_vault`. When the full number is needed (e.g., to call the MoMo API), it is decrypted at runtime and never persisted in plain text outside the vault.

---

## Vault — AES-256-GCM for `[SEC]` fields

The `Vault` module (`YagyeCore.Shared.Vault`) encrypts credentials, API keys, webhook secrets, and payout destination details. This is symmetric encryption, not per-subject key rotation — it is for confidentiality of Yagye's own secrets, not for data subject rights.

```
Wire format: <<iv::12, tag::16, ciphertext::binary>>
Algorithm:   AES-256-GCM
Key source:  CREDENTIAL_ENCRYPTION_KEY env var (64-char hex = 32 bytes)
AAD:         "yagye_credential_v1" or "yagye_api_key_v1"
```

### What's encrypted with Vault

| Table | Field | What it contains |
|---|---|---|
| `provider_credentials` | `encrypted_payload` | PSP API credentials (key_id, secret, etc.) |
| `merchant_webhook_endpoints` | `webhook_secret_encrypted` | HMAC signing secret for outbound webhooks |
| `api_keys` | `secret_encrypted` | Raw API key (returned once at creation, never again) |
| `payout_recipients` | encrypted details column | Payout card/bank details |
| `payout_destinations` | encrypted details column | Settlement bank/wallet destination details |

For production, `encrypted_payload` can be replaced by `secret_name` (an AWS Secrets Manager path). When `secret_name` is set, `encrypted_payload` is null — credentials are fetched from Secrets Manager at runtime and never stored in the database.

### Key rotation

Vault uses a single symmetric key (not per-row). To rotate: re-encrypt all active credentials with the new key, update the env var, deploy. No data key destruction is involved — this is an operational key rotation, not an erasure.

---

## Portal auth secrets (Active Record Encryption)

The Rails portal encrypts `otp_secret` (TOTP tokens) using **Active Record Encryption**, which is a separate key from Yagye Core's Vault. Keys are generated with:

```sh
bin/rails db:encryption:init
```

Three env vars result: `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY`, `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT`. These must never be rotated without a migration pass — re-keying without a re-encryption pass makes all existing TOTP secrets unreadable.

---

## What never appears in logs

The observability stack enforces PII exclusion at multiple layers. These fields must **never** appear in any log line, OpenTelemetry span attribute, or metric label:

| Field | Rule |
|---|---|
| `user_email` | Explicitly excluded from all structured log output |
| `msisdn` / phone number (full) | Logs must use `msisdn_masked` or `msisdn_hash` |
| Card PAN | Never stored or logged — only the transient token reference |
| CVV | Never stored or logged at any point |
| `kyb_documents` content | Redacted by `otelcol.processor.attributes` in Grafana Alloy before export |
| Provider credentials | Never logged — always via Vault decrypt at runtime |
| IP addresses (checkout) | Stored for MSA signing evidence; excluded from application logs |

Grafana Alloy (`otelcol.processor.attributes`) performs a server-side strip of any KYB document paths before spans reach Loki/Tempo. This protects against developer slip-ups where a document path or customer reference ends up in a trace.

---

## Merchant PII that is stored plain (intentional)

Some merchant contact data is not vaulted at this stage because:
1. The merchant is a business entity, not necessarily a natural person
2. The data is needed frequently (settlement dispatch, ops contact) and vaulting it adds latency without clear regulatory obligation for entity-level data

| Field | Table | Rationale |
|---|---|---|
| `general_email`, `support_email`, `disputes_email` | `merchant_contacts` | Business contact addresses, not personal |
| `phone_number` | `merchant_contacts` | Business phone |
| `settlement_msisdn` | `merchant_settlement_controls` | Required for payout dispatch; tagged `[PII]` for future vaulting |
| `settlement_account_number` | `merchant_settlement_controls` | Same |
| `signatory_name`, `signatory_email` | `merchant_service_agreements` | MSA evidence; tagged `[PII]` |

These are tagged `[PII]` in the DBML as a marker for P22 vaulting. They are plain text today but will move behind `subject_ref` when the data protection tooling phase ships.

---

## `data_subject_requests` (deferred — P22+)

The workflow for handling formal data subject requests (access, rectification, erasure, portability, objection under Ghana DPA / GDPR) is defined in the schema but not yet built:

```
data_subject_requests:
  kind: access | rectification | erasure | portability | objection
  deletion_method: hard_delete | crypto_shred | anonymise | never
```

The `crypto_shred` deletion method maps to the PII vault key destruction described above. `never` applies to fields Yagye is legally required to retain (e.g., MSA signatory, AML screening results).

When this ships, the ops portal will expose a workflow for compliance staff to process DSRs, with SoD controls so a single operator cannot approve their own erasure request or erase without audit trail.

---

## Summary — protection method by data type

| Data type | Protection | Table(s) |
|---|---|---|
| Customer MSISDN (full) | PII vault (AES-256-GCM, per-subject KMS key) | `pii_vault` |
| Customer MSISDN (display) | Masking (`024XXX4567`) | `payment_mobile_money_details`, `account_verifications` |
| Customer MSISDN (analytics) | SHA-256 hash (irreversible) | `payments.metadata`, `payment_mobile_money_details` |
| Customer name, email, DOB | PII vault | `pii_vault` |
| Beneficial owner identity | PII vault | `pii_vault` |
| Cardholder name | PII vault reference (`subject_ref`) | `payment_card_details` |
| Card PAN / CVV | Never stored — transient token only | n/a |
| PSP credentials | AES-256-GCM via Vault or Secrets Manager | `provider_credentials` |
| Webhook signing secret | AES-256-GCM via Vault | `merchant_webhook_endpoints` |
| API key (raw) | AES-256-GCM via Vault | `api_keys` |
| TOTP secret | Active Record Encryption (portal) | portal `users` |
| Payout destination details | AES-256-GCM via Vault | `payout_recipients`, `payout_destinations` |
| Merchant contact PII | Plain text (tagged `[PII]`, deferred to P22) | `merchant_contacts`, `merchant_settlement_controls`, `merchant_service_agreements` |
