# Card Payments — Architecture & Relationships

**Last updated:** 2026-12-25

This document covers how card payments fit into Yagye's PSP model, the relationships with CyberSource and Visa, and the end-to-end flows for collection and payout.

---

## Yagye's position in the card ecosystem

Yagye is the PSP — not an orchestration layer on top of someone else's acquiring. This distinction matters for every architectural decision:

```
Customer
   │  card details
   ▼
Yagye Checkout (CyberSource Microform iframes)
   │  transient token
   ▼
Yagye Core
   │  POST /pts/v2/payments + tokenInformation.transientTokenJwt
   ▼
CyberSource (Yagye's card acquirer)
   │  network routing
   ▼
Visa / Mastercard network
   │
   ▼
Issuing bank (customer's bank)
```

CyberSource is Yagye's acquiring relationship — Yagye holds the CyberSource merchant account, not individual merchants. Funds settle from CyberSource to Yagye's settlement bank account; Yagye then distributes net amounts to merchants via its payout engine.

This is **Model A** (`credential_source = 'platform'`). The card equivalent of Yagye holding the MTN MoMo Collections account.

---

## The three card-related providers

| Provider | Purpose | Adapter |
|---|---|---|
| CyberSource | Card collection (Visa/MC acquiring) | `CyberSourceAdapter` |
| Visa Direct | Card disbursement (push to debit/credit card) | `VisaDirectAdapter` |
| Visa Accept | Merchant enrollment as Visa recipient | `VisaAcceptAdapter` |

These are distinct products from two different companies (CyberSource is a Visa subsidiary; Visa Direct and Visa Accept are Visa network products). They share authentication patterns (HTTP Signature) but have different APIs and purposes.

---

## Card network anatomy — acquirer, issuer, and network

Every card payment involves four principals. Understanding their roles explains every fee, every settlement delay, and every risk decision Yagye makes.

```
┌──────────────────────────────────────────────────────────┐
│                    CARD NETWORK                           │
│              (Visa / Mastercard)                          │
│                                                          │
│  Routes authorisation messages between acquirer          │
│  and issuer in real time (<2 seconds).                   │
│  Clears and nets positions daily.                        │
│  Charges network assessment fee (~0.1% of volume).       │
└───────────────┬──────────────────────────┬───────────────┘
                │                          │
                │ auth request             │ auth response
                ▼                          ▲
┌───────────────────────┐    ┌──────────────────────────┐
│      ACQUIRER         │    │        ISSUER             │
│   (CyberSource /      │    │  (Customer's bank —       │
│    Yagye's bank)      │    │   GCB, Ecobank, Access,   │
│                       │    │   Absa, or any card        │
│ Yagye holds a         │    │   issuer globally)         │
│ CyberSource merchant  │    │                           │
│ account.              │    │ Approves/declines based    │
│                       │    │ on: credit limit, fraud    │
│ CyberSource acts as   │    │ rules, 3DS challenge.      │
│ Yagye's payment       │    │                           │
│ processor, connecting │    │ Earns interchange fee      │
│ Yagye to Visa/MC      │    │ (~1.5–2.5% consumer)      │
│ network.              │    │ from each transaction.     │
└───────────────────────┘    └──────────────────────────┘
          │
          │ daily settlement wire
          ▼
┌───────────────────────┐
│   YAGYE'S SETTLEMENT  │
│   BANK ACCOUNT        │
│   (commercial bank    │
│    in Ghana)          │
└───────────────────────┘
```

### Role of each principal

**Issuer** — the customer's bank that issued the card. Approves or declines the transaction in real time. Receives the interchange fee (a portion of the transaction amount) as compensation for extending credit to the cardholder and for absorbing fraud risk.

**Card network** — Visa or Mastercard. Routes the authorisation message between issuer and acquirer in real time. Clears and settles netted positions between all acquiring and issuing banks daily. Charges a small network assessment fee (also called a "dues and assessment" fee) on gross volume.

**Acquirer** — the bank or processor that holds Yagye's merchant account. For Yagye, this is **CyberSource** acting as processor, sitting in front of a sponsoring acquiring bank. CyberSource collects card payments on Yagye's behalf, handles network connectivity, fraud screening, and periodic settlement to Yagye's bank.

**Yagye** — the merchant of record in this model. Yagye is the entity with the acquiring agreement, not individual sub-merchants. Yagye aggregates all merchant payments through its own CyberSource account, then distributes to merchants via its payout engine.

This is fundamentally different from a marketplace model (where individual merchants each have their own CyberSource sub-merchant account). Yagye IS the merchant.

---

## Card fee stack

Every card payment generates costs that must be covered before Yagye earns its margin. The fee stack from bottom to top:

```
Gross payment amount: GHS 100.00
  │
  ├─ Interchange fee (to issuing bank): ~GHS 2.00   (≈ 2.0%, varies by card type)
  ├─ Network assessment (to Visa/MC):   ~GHS 0.10   (≈ 0.1%)
  ├─ CyberSource processing fee:        ~GHS 0.30   (≈ 0.25% + per-txn)
  │                                                 ─────────────────
  │  CyberSource pays to Yagye:          GHS 97.60  (net settlement)
  │
  ├─ Yagye's platform fee (psp_margin): ~GHS 2.50   (from pricing_rules)
  │                                                 ─────────────────
  └─ Merchant receives:                  GHS 95.10  (net_amount on payout)
```

Yagye's margin is the spread between what CyberSource charges Yagye (interchange + network + processing) and what Yagye charges the merchant via its pricing plan. If CyberSource's all-in cost is 2.35% and Yagye charges the merchant 2.5%, Yagye earns ~0.15% plus per-transaction revenue.

**In the ledger,** only Yagye's own fee is recorded explicitly (`fee_records`, `fee_charged` entry). The interchange, network, and CyberSource processing fees are deducted upstream — they reduce what CyberSource deposits to Yagye's bank. They appear in Yagye's reconciliation against CyberSource's settlement reports, not as explicit ledger postings. The `payment_received` debit to `settlement_pending` is always the **gross payment amount** the customer paid; the variance against the actual bank deposit is the upstream cost stack reconciled at settlement time.

---

## Settlement bank partnership

Yagye must hold a commercial bank account in Ghana where CyberSource (and MTN, AirtelTigo, Telecel) deposit settlement funds. This is distinct from the PSP relationship — CyberSource is the processor; a licensed Ghanaian commercial bank is the account-holder.

### Significance of the bank relationship

1. **Bank of Ghana e-money licence** — holding customer float in Ghana requires a BoG e-money issuer licence or a partnership with a licensed deposit-taking institution. The settlement bank account is the regulated vehicle for holding merchant funds in trust.

2. **Segregation of funds** — Yagye's settlement bank account must be separate from its operational/expense account. BoG regulation (and PCI DSS) requires customer funds not to be commingled with Yagye's own working capital.

3. **Settlement timing** — CyberSource typically settles T+1 or T+2 (one to two banking days after the transaction). MTN MoMo settles in near-real-time. This creates an asymmetry: Yagye's ledger shows `merchant_payable` increasing the moment a payment succeeds, but the actual bank credit arrives days later for cards. The `settlement_pending` account bridges this gap.

4. **Payout rail for merchants** — Yagye pays merchants from its settlement bank account via MTN MoMo disbursements (for mobile wallet payouts) or bank wire (for bank account payouts). The bank must support these outbound rails.

---

## Float handling — where money lives at each stage

"Float" is the aggregate of all funds Yagye holds on behalf of merchants between collection and payout. This is Yagye's most significant operational liability.

### Stage-by-stage position

```
STAGE 1: Payment authorised by CyberSource
  Card charged ✓, funds reserved at issuing bank
  CyberSource holds the funds (pending batch settlement)
  Yagye ledger: DR settlement_pending / CR merchant_payable
  Bank account: NO CHANGE YET
  Float location: CyberSource's clearing pool

STAGE 2: T+1/T+2 — CyberSource batch settlement
  CyberSource deposits net amount to Yagye's settlement bank account
  Yagye's bank: BALANCE INCREASES
  Yagye ledger: DR yagye_float / CR settlement_pending
                (clears the pending entry; float now reflects bank position)
  Float location: Yagye's commercial bank account

STAGE 3: Merchant payout initiated
  PayoutSagaWorker commits the payout
  Yagye ledger: DR merchant_payable / CR payout_transit
  Bank account: NO CHANGE (committed but not yet dispatched)
  Float location: Yagye's commercial bank account (transit)

STAGE 4: Bank wire / MoMo disbursement dispatched
  BankDispatchWorker sends the funds
  Yagye's bank: BALANCE DECREASES
  Yagye ledger: DR payout_transit / CR yagye_float
  Float location: in transit to merchant's bank/wallet

STAGE 5: Merchant receives funds
  Float extinguished — obligation fulfilled
```

### Why `settlement_pending` allows negative

Between Stage 1 and Stage 2, `settlement_pending` can be debited before the offsetting bank credit arrives. If Yagye processes GHS 10,000 in card payments on Monday, `settlement_pending` holds that balance. When CyberSource settles on Wednesday, it clears. During that window, the account is a "receivable" — Yagye's entitlement to funds that have been authorised but not yet wired. `allows_negative: true` reflects that this is an asset account that represents future inflows, not a liability that can go into deficit.

---

## Merchant balances — ledger vs bank

This is the most important distinction to understand about Yagye's float model: **merchant balances exist only in Yagye's double-entry ledger. They are not bank accounts.**

### Where the money actually sits

```
┌───────────────────────────────────────────────────────────┐
│          YAGYE'S SETTLEMENT BANK ACCOUNT                  │
│                                                           │
│  Aggregate balance = sum of:                              │
│    + All collected but not-yet-paid-out merchant funds    │
│    + Yagye's own accumulated fee revenue                  │
│    - Funds in transit to merchants (initiated payouts)    │
│    - Reserve holds                                        │
│                                                           │
│  One bank account. All merchants' money pooled here.      │
└──────────────────────────┬────────────────────────────────┘
                           │
       ┌───────────────────┼────────────────────┐
       │                   │                    │
       ▼                   ▼                    ▼
  Merchant A's        Merchant B's         Yagye's own
  merchant_payable    merchant_payable     processing_revenue
  (ledger account)    (ledger account)     (ledger account)
  GHS 1,200           GHS 3,400            GHS 890
```

### Why this matters

**Merchants do not have segregated bank accounts with Yagye.** A merchant's "balance" is Yagye's ledger record of what it owes that merchant. The actual money backing all merchant payables sits commingled in Yagye's settlement bank account, allocated only by the ledger.

This is the standard PSP model. It creates several obligations:

1. **Yagye must never spend merchant funds** — the bank account balance must always be sufficient to cover the sum of all `merchant_payable` ledger balances. The `LedgerIntegrityWorker` running every 15 minutes validates this invariant continuously. Any discrepancy is a solvency signal.

2. **Bank of Ghana trust account requirement** — BoG e-money regulations require merchant float to be held in a designated trust account, separate from Yagye's operational expenses. The settlement bank account is this trust vehicle.

3. **Payout velocity is constrained by real bank balance** — the payout saga checks `merchant_payable >= payout.amount` on the ledger, but the BankDispatchWorker ultimately deducts from the same pool. If Yagye's bank account is below the sum of all pending payouts (e.g. if CyberSource settlement is delayed), payouts will be queued at `awaiting_funds` state until the settlement arrives.

4. **Reserves and escrow are real reductions** — `merchant_reserve` and `escrow_held` ledger entries represent portions of the merchant's payable that are genuinely locked. The `reserves_hold` entries reduce `merchant_payable`, not `yagye_float` — the merchant is bearing the reserve cost, not Yagye.

### Reading a merchant's balance

The balance a merchant sees in the portal (and what Yagye uses to gate payouts) is:

```
merchantPayableBalance = SUM(ledger_postings WHERE account = merchant_payable AND merchant_id = X)
```

Surfaced as `Ledger.get_merchant_payable_balance/2`. This is a single row lookup from `ledger_balances` (O(1)), not a full scan. The `LedgerIntegrityWorker` periodically verifies the cached balance matches the full posting sum.

The `net_amount` field on a completed payout is the amount after Yagye's platform fee — what the merchant actually receives in their bank/wallet.

---

## Model A vs Model B for cards

### Model A — Yagye holds the PSP account (default)

Yagye's CyberSource merchant account processes all card payments. Settlement flows to Yagye's bank account. Yagye deducts its margin fee and pays out to merchants.

```
provider_credentials.merchant_id IS NULL   ← platform-level credential
credential_source = 'platform'              ← stamped on payment_attempt at dispatch
```

Ledger entries:
1. `payment_received`: DR `settlement_pending` / CR `merchant_payable`
2. `fee_charged` (kind: `psp_margin`): DR `merchant_payable` / CR `processing_revenue`

### Model B — Enterprise merchant's own Stripe/PSP (future, P13+)

Large enterprise merchants may connect their own CyberSource or Stripe account. The PSP settles directly to the merchant's bank; Yagye never holds those funds. Yagye earns an orchestration fee only.

```
provider_credentials.merchant_id IS NOT NULL   ← merchant-scoped credential
credential_source = 'merchant'                 ← stamped at dispatch
```

Ledger entries:
1. `payment_received`: **skipped** — Yagye is not in the money flow
2. `fee_charged` (kind: `orchestration_fee`): DR `merchant_payable` / CR `processing_revenue`

**The Stripe adapter stub in the codebase is a placeholder for Model B.** It is not for Yagye's own card processing. When a Model B merchant uses Stripe, our adapter calls their Stripe account with their credentials.

---

## Card collection flow (CyberSource Microform)

Yagye uses **CyberSource Microform v2** for PCI SAQ-A compliance. Card numbers and CVV are entered into CyberSource-hosted iframes on Yagye's checkout page — card data never touches Yagye's servers.

### Why Microform instead of a redirect

Redirect-based hosted pages (like CyberSource Unified Checkout, Stripe Checkout) take customers away from Yagye's checkout page. Microform keeps the customer on Yagye's checkout (`pay.yagye.com`) while hosting the sensitive fields on CyberSource's domain in iframes. This is the right UX for a PSP — Yagye's checkout is the product.

### End-to-end sequence

```
1. CHECKOUT MOUNT (server-side)
   CheckoutLive.mount/3
     → CoreClient.get_card_capture_context(session_id)
     → GET /internal/checkout/sessions/:id/card-capture-context
     → CheckoutController.card_capture_context/2
     → Providers.create_card_capture_context(session, merchant, origins)
     → CyberSourceAdapter.create_flex_session(credential, target_origins)
     → POST https://apitest.cybersource.com/microform/v2/sessions
         body: {
           "clientVersion": "v2",
           "targetOrigins": ["https://pay.yagye.com"],
           "allowedCardNetworks": ["VISA", "MASTERCARD", "MAESTRO"],
           "allowedPaymentTypes": ["CARD"]
         }
     ← captureContext JWT (valid 15 min)

2. FRONTEND SETUP (client-side JavaScript hook)
   CyberSourceMicroform hook mounted
     → decode captureContext JWT payload
     → extract ctx[0].data.clientLibrary (dynamic URL, unique per session)
     → extract ctx[0].data.clientLibraryIntegrity (SRI hash)
     → dynamically append <script src="{clientLibrary}" integrity="{clientLibraryIntegrity}">
     → script.onload:
         const flex = new Flex(captureContext)
         const microform = flex.microform({ styles: ... })
         microform.createField('number').load('#cs-number-container')
         microform.createField('securityCode').load('#cs-cvv-container')
     ← card number + CVV iframes rendered on page

3. CUSTOMER ENTERS CARD DETAILS
   Customer types in CyberSource-hosted iframes
   Customer enters expiry + name in plain HTML inputs (not in iframe)
   Customer clicks "Pay"

4. TOKENIZATION (client-side)
   CheckoutLive pushes "cybersource_tokenize" event to hook
   hook calls:
     microform.createToken({ expirationMonth: "12", expirationYear: "2028" }, callback)
     ← transientToken JWT (valid 15 min, type: "mf-2.0.0")
   hook pushes "cybersource_pm_ready" with transient_token to LiveView

5. CHARGE (server-side)
   CheckoutLive.submit_card_cybersource/2
     → Payments.charge(payment, %{transient_token: transientToken})
     → CyberSourceAdapter.charge(payment, attempt, credential)
     → POST https://apitest.cybersource.com/pts/v2/payments
         body: {
           "clientReferenceInformation": {"code": attempt.idempotency_token},
           "processingInformation": {"commerceIndicator": "internet"},
           "orderInformation": {
             "amountDetails": {"totalAmount": "10.00", "currency": "GHS"},
             "billTo": { name, email, phone, address }
           },
           "tokenInformation": {"transientTokenJwt": "eyJ..."}
         }
     ← {"id": "...", "status": "AUTHORIZED"}

6. PAYMENT STATE MACHINE
   AUTHORIZED              → payment.succeeded, ledger posted
   AUTHORIZED_PENDING_REVIEW → payment.pending_provider, fraud hold, keep polling
   PENDING_AUTHENTICATION  → payment.pending_provider, 3DS challenge required
   DECLINED                → payment.failed, definite_failure
```

### PCI scope

Yagye maintains **PCI DSS SAQ-A** compliance. Card data is entered into CyberSource-hosted iframes and tokenised before it ever reaches Yagye's servers. The `transientTokenJwt` received server-side is a reference token — it contains no raw card data.

The `clientLibrary` URL and `clientLibraryIntegrity` hash **must be loaded dynamically from the captureContext JWT** and must not be hardcoded. PCI DSS 4.0.1 requirement 6.4.3 (Subresource Integrity) requires this. Hardcoding the script URL is a compliance violation.

---

## Card payout flow (Visa Direct)

When Yagye pays out to a merchant or sub-merchant recipient who has a debit or credit card on file, the payout goes via **Visa Direct** (push-to-card).

```
PayoutSagaWorker
  │  load_payout_target → resolve recipient's card token
  │
  ▼
VisaDirectAdapter.disburse(payout, credential)
  │  POST /visadirect/fundstransfer/v1/pushfundstransactions
  │  body includes:
  │    amount, localTransactionDateTime, surcharge,
  │    senderAccountNumber (Yagye's settlement account),
  │    recipientPrimaryAccountNumber (recipient's card),
  │    businessApplicationId: "FD" (funds disbursement)
  │
  ├─ {:ok, %{provider_reference: transactionIdentifier}}
  │    → Payouts.mark_paid, Ledger.post_payout_settled
  │
  └─ {:pending, _} or {:error, _}
       → Oban retries with backoff
```

Visa Direct settlement occurs in near-real-time for most card issuing banks (seconds to minutes). Yagye's settlement bank account is debited in the nightly settlement with Visa.

### Visa Direct vs MoMo for payouts

| | Visa Direct | MTN MoMo Disbursements |
|---|---|---|
| Rail | Visa network (card-to-card) | MTN mobile wallet |
| Speed | Near real-time (card-to-card) | Seconds to minutes |
| Coverage | Any Visa debit/credit card globally | MTN Ghana subscribers |
| Recipient requirement | Must have a Visa card on file | Must have MTN MoMo number |
| Settlement to Yagye | Nightly from Visa | Real-time from MTN |

---

## Merchant enrollment (Visa Accept)

Before Yagye can push payouts to a merchant's debit card via Visa Direct, the merchant must be **enrolled as a Visa recipient** (sometimes called "Enroll Seller" or "Enroll Recipient"). This one-time enrollment:

1. Validates the merchant's card identity with Visa
2. Creates a Visa token linked to the merchant's card
3. Returns a `paymentCredentialToken` stored against the merchant's payout recipient record

```
Merchant goes through enrollment flow in Portal
  │
  ▼
VisaAcceptAdapter.enroll_seller(merchant, card_data, credential)
  │  POST /visaacceptance/v2/seller/enroll
  │  body: { merchantId, cardNumber, cardholderName, ... }
  │
  ← { paymentCredentialToken: "...", status: "ENROLLED" }

Token stored on payout_recipients.card_token
Used in all future VisaDirectAdapter.disburse calls
```

This is distinct from the customer checkout flow — it is a merchant-side admin operation performed once during onboarding, not per-payment.

---

## CyberSource authentication (HTTP Signature)

All CyberSource API calls (Microform sessions, payment charges, payment queries) use **HMAC-SHA256 HTTP Signature** authentication.

### Signed headers

| Request type | Signed headers |
|---|---|
| POST (session creation, charge) | `host date request-target digest v-c-merchant-id` |
| GET (query charge status) | `host date request-target v-c-merchant-id` |

The `Digest` header is the SHA-256 hash of the request body: `SHA-256=<base64(sha256(body))>`.

### Authorization header format

```
Authorization: Signature keyid="<key_id>",
               algorithm="HmacSHA256",
               headers="host date request-target digest v-c-merchant-id",
               signature="<base64(hmac_sha256(decoded_secret, signature_string))>"
```

The `Signature ` scheme prefix is required. The shared secret in the credential is base64-encoded and must be decoded to raw bytes before use as the HMAC key.

### Credential fields

Stored in `provider_credentials.encrypted_payload`:

```json
{
  "organization_id": "yagye_id_1798127992",
  "key_id":          "ca064711-6c5f-478e-8ca9-5c02c9cd0b71",
  "shared_secret":   "<base64-encoded secret>",
  "base_url":        "https://apitest.cybersource.com"
}
```

For production, `base_url` changes to `https://api.cybersource.com` and the organization_id/key_id come from the production Business Center.

---

## Routing engine for cards

Cards route to CyberSource via platform-scoped routing rules seeded in `priv/repo/seeds.exs`:

```
Priority 100: method == "card" → CyberSource (sandbox + live modes)
Priority 9999: method == "mobile_money" → MTN MoMo (catch-all)
```

For Model B merchants, merchant-scoped rules at a lower priority number (higher precedence) can redirect card payments to their own Stripe or CyberSource account before the platform rules are evaluated.

---

## Sandbox and test credentials

| Field | Value |
|---|---|
| Merchant ID | `yagye_id_1798127992` |
| Key type | REST Shared Secret |
| Base URL | `https://apitest.cybersource.com` |
| Business Center | `https://ebctest.cybersource.com` |

**Note:** As of 2026-12-25, the sandbox account requires CyberSource to provision Microform v2 for this merchant (support case 003005753 submitted). Other API endpoints (`/pts/v2/payments`, `/reporting/v3/...`) work correctly with the existing credentials. Once provisioned, the full Microform flow will work end-to-end.

### Test cards (once Microform is provisioned)

Standard CyberSource sandbox test cards apply. Use expiry `12/2028` and CVV `123`.

| Card number | Expected result |
|---|---|
| 4111 1111 1111 1111 | AUTHORIZED |
| 4000 0000 0000 0002 | DECLINED |
| 4000 0000 0000 0101 | AUTHORIZED_PENDING_REVIEW |

---

## Why not Paystack for GHS cards?

Paystack supports Visa/Mastercard in Ghana. We use CyberSource instead because:

1. **Direct acquiring relationship** — CyberSource gives Yagye a direct card acquirer relationship with Visa/Mastercard, not a sub-merchant arrangement under Paystack's licence.
2. **Visa Direct access** — CyberSource's acquiring relationship enables push-to-card payouts via Visa Direct. Paystack does not expose this.
3. **PCI Microform** — CyberSource's Microform is the established solution for inline card entry at SAQ-A scope.
4. **Multi-currency** — CyberSource processes USD as well as GHS, which Paystack does not.

When Yagye achieves direct GhIPSS NRT membership (Ghana's national card acquiring infrastructure), CyberSource can be replaced by a direct GhIPSS adapter with no changes to the routing engine — just a new provider row and credential.
