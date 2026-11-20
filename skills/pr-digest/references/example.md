# Worked example

Input: branch adding per-tenant webhook delivery to a FastAPI service with a Celery worker. ~640 lines across 17 files.

Output (exactly what gets pasted as the PR body):

````markdown
## Summary

Adds tenant-configurable webhooks. Tenants register endpoints; order state changes now enqueue signed deliveries handled by a new Celery worker with retries.

- New `/v1/webhooks` CRUD routes
- `order.status_changed` event now carries `tenant_id` and `previous_status`
- New `webhook_endpoint` and `webhook_delivery` tables

> [!WARNING]
> **Breaking:** `GET /v1/orders/{id}` no longer returns `internal_notes`. The admin dashboard reads it — needs the companion PR merged first.

## Change map

```text
app/
├── api/
│   ├── routes/
│   │   ├── webhooks.py            +  +118        new CRUD routes
│   │   └── orders.py              ~  +6 −9       internal_notes dropped from response
│   └── schemas/
│       ├── webhook.py             +  +54
│       └── order.py               ~  +2 −3
├── models/
│   └── webhook.py                 +  +61
├── services/
│   ├── orders.py                  ~  +14 −2      emits event on status change
│   └── webhook_signing.py         +  +38         HMAC-SHA256
└── workers/
    └── webhook_delivery.py        +  +97         new Celery task
alembic/versions/
└── 7f3a_add_webhooks.py           +  +72
tests/   (6 files)                 ~  +188 −4
```

## API changes

| | Method | Route | Change |
| --- | --- | --- | --- |
| 🟢 | `POST` | `/v1/webhooks` | new |
| 🟢 | `GET` | `/v1/webhooks` | new |
| 🟢 | `DELETE` | `/v1/webhooks/{id}` | new |
| 🔴 | `GET` | `/v1/orders/{id}` | response: `internal_notes` removed — **breaking** |

All new routes require `tenant:admin` scope.

#### `POST /v1/webhooks`

```diff
+// request
+{
+  url: string              // https only, validated
+  events: ("order.status_changed" | "order.refunded")[]
+  description?: string
+}
+
+// response 201
+{
+  id: uuid
+  url: string
+  events: string[]
+  secret: string           // returned once, never again
+  created_at: datetime
+}
```

#### `GET /v1/orders/{id}`

```diff
 // response 200
 {
   id: uuid
   status: "pending" | "paid" | "shipped" | "cancelled"
-  internal_notes: string | null
   ...
 }
```

## Data model

```mermaid
erDiagram
    TENANT {
        uuid id PK
    }
    WEBHOOK_ENDPOINT {
        uuid id PK "NEW TABLE"
        uuid tenant_id FK
        text url
        text secret_hash "argon2"
        text_array events
        boolean active "default true"
        timestamptz created_at
    }
    WEBHOOK_DELIVERY {
        uuid id PK "NEW TABLE"
        uuid endpoint_id FK
        text event_type
        jsonb payload
        int attempt "default 0"
        text status "pending sent failed"
        timestamptz next_attempt_at "indexed"
    }
    TENANT ||--o{ WEBHOOK_ENDPOINT : "registers (NEW)"
    WEBHOOK_ENDPOINT ||--o{ WEBHOOK_DELIVERY : "delivers (NEW)"
```

| Migration | Reversible | Locking / backfill |
| --- | --- | --- |
| `7f3a_add_webhooks` | ✅ drops both tables | new tables only, no lock on existing data |

## Events & jobs

| | Kind | Name | Change |
| --- | --- | --- | --- |
| 🟡 | event | `order.status_changed` | payload extended |
| 🟢 | celery task | `deliver_webhook` | new, queue `webhooks`, max 8 retries, exp backoff |

```diff
 // order.status_changed
 {
   order_id: uuid
   status: string
+  previous_status: string
+  tenant_id: uuid
   occurred_at: datetime
 }
```

## Behavior changes

| Scenario | Before | After |
| --- | --- | --- |
| Order status changes | event published, no external effect | also enqueues one delivery per matching endpoint |
| Endpoint returns 5xx | — | retried up to 8× (1m → ~2h), then `failed` |
| Endpoint returns 4xx | — | marked `failed`, no retry |

## Review focus

1. **Signature scheme** — [`services/webhook_signing.py#L12-L31`](https://github.com/acme/orders/blob/9c1e2f0/app/services/webhook_signing.py#L12-L31): timestamp included in signed string? Constant-time compare on verify?
2. **Enqueue inside transaction** — [`services/orders.py#L140-L152`](https://github.com/acme/orders/blob/9c1e2f0/app/services/orders.py#L140-L152): task enqueued before commit; worker may read uncommitted order. Consider `transaction.on_commit`.
3. **SSRF** — [`api/schemas/webhook.py#L18-L27`](https://github.com/acme/orders/blob/9c1e2f0/app/api/schemas/webhook.py#L18-L27): https check only; private IP ranges not blocked.
4. **Retry classification** — [`workers/webhook_delivery.py#L55-L80`](https://github.com/acme/orders/blob/9c1e2f0/app/workers/webhook_delivery.py#L55-L80): timeouts treated as 4xx (no retry)?

## Config & deploy

- New env: `WEBHOOK_TIMEOUT_SECONDS` (default 10), `WEBHOOK_MAX_ATTEMPTS` (default 8)
- New Celery queue `webhooks` — worker deployment needs `-Q webhooks`
- Deploy order: migration → API → worker

## Testing

- Added: CRUD routes + scope checks, signing round-trip, retry/backoff schedule, 4xx vs 5xx handling
- Not covered: delivery against real HTTP endpoint, concurrent status changes

<details>
<summary>All changed files (17)</summary>

| Status | File | +/− |
| --- | --- | --- |
| A | `app/api/routes/webhooks.py` | +118 |
| M | `app/api/routes/orders.py` | +6 −9 |
| A | `app/api/schemas/webhook.py` | +54 |
| M | `app/api/schemas/order.py` | +2 −3 |
| A | `app/models/webhook.py` | +61 |
| M | `app/services/orders.py` | +14 −2 |
| A | `app/services/webhook_signing.py` | +38 |
| A | `app/workers/webhook_delivery.py` | +97 |
| A | `alembic/versions/7f3a_add_webhooks.py` | +72 |
| M | `app/core/config.py` | +4 |
| M | `app/workers/celery_app.py` | +3 −1 |
| A | `tests/api/test_webhooks.py` | +76 |
| A | `tests/services/test_webhook_signing.py` | +31 |
| A | `tests/workers/test_webhook_delivery.py` | +58 |
| M | `tests/api/test_orders.py` | +4 −4 |
| M | `tests/conftest.py` | +11 |
| M | `tests/factories.py` | +8 |

</details>
````

## Small-PR example

A 40-line bugfix with no contract change gets only this:

````markdown
## Summary

Fixes double-charging when Stripe retries `invoice.paid` within 1s.

## Change map

```text
app/
├── webhooks/stripe.py      ~  +9 −3
└── tests/test_stripe.py    ~  +28
```

## Review focus

1. **Dedup key** — [`webhooks/stripe.py#L44-L52`](https://github.com/acme/billing/blob/ab12cd3/app/webhooks/stripe.py#L44-L52): uses `event.id` with `INSERT ... ON CONFLICT DO NOTHING`; check the unique index exists in prod.
````
