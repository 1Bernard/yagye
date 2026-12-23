# Environment Bootstrap Runbook

Standing up Yagye from scratch — either locally or for the first time in a new
environment. Every trap in this document was hit in practice. Read it before you
touch `docker compose`.

---

## Architecture at a glance

| Service | DB name | Schema managed by |
|---|---|---|
| `yagye_core` | `yagye_core_dev` / `yagye_core_prod` | Ecto — `Release.migrate()` runs at container boot |
| `yagye_simulator` | `gateway_simulator_dev` | Ecto — `Release.migrate()` runs at container boot |
| `yagye_checkout` | `yagye_checkout_dev` | Ecto — `Release.migrate()` runs at container boot |
| `yagye_portal` | `yagye_portal_development` / `yagye_portal_production` | Rails — **migrations do NOT run at boot; must be run explicitly** |

Each app has its own PostgreSQL database. Resetting one DB does not affect the others.

---

## Startup order (enforced by `depends_on` in `docker-compose.yml`)

```
PostgreSQL (healthy)
  └─► Core (healthy) ──────────────────────────────► Portal
  └─► Simulator (waits for Core to be healthy first)
  └─► Checkout (healthy)
Redpanda (healthy) ─────────────────────────────────► Portal (also depends on this)
Redis (healthy) ─────────────────────────────────────► Core, Portal
RabbitMQ (healthy) ──────────────────────────────────► Core
Floci / Mailpit / Alloy — started concurrently
```

**Simulator waits for Core.** This is intentional — Simulator calls Core's webhook
endpoint on payment completion. If Core isn't ready, Simulator boot hangs until it is.

---

## Full fresh-start sequence

Work from the repo root (all `docker compose` commands reference
`infra/docker/docker-compose.yml` via `-f` or by running from that directory).

### Step 1 — Wipe volumes and stop everything (if resetting)

Skip this step on a first-time setup where there is nothing to wipe.

```bash
docker compose -f infra/docker/docker-compose.yml down
docker volume rm docker_postgres_data docker_redpanda_data \
                 docker_rabbitmq_data docker_redis_data
```

### Step 2 — Build all application images

```bash
docker compose -f infra/docker/docker-compose.yml build \
  yagye_core yagye_simulator yagye_checkout yagye_portal
```

> **Gotcha:** `docker compose up -d` does NOT rebuild images. It runs whatever
> image was last built. Always build after a code change before restarting.

### Step 3 — Start infrastructure; wait for Postgres

```bash
docker compose -f infra/docker/docker-compose.yml up -d \
  db redpanda rabbitmq redis floci mailpit alloy
```

Wait for Postgres to be healthy before proceeding — the init script that creates
all app databases (`yagye_core_dev`, `yagye_portal_development`, etc.) runs only
at this point:

```bash
until docker compose -f infra/docker/docker-compose.yml ps db \
  | grep -q "healthy"; do sleep 2; done && echo "DB ready"
```

### Step 4 — Start Core and manually run migrations

Core's `command:` calls `Release.migrate()` before starting, but on a **fresh**
volume this call races against Postgres initialization and silently fails. Always
verify by running it explicitly after Core is healthy:

```bash
docker compose -f infra/docker/docker-compose.yml up -d yagye_core

# Wait for Core to be healthy
until docker compose -f infra/docker/docker-compose.yml ps yagye_core \
  | grep -q "healthy"; do sleep 2; done && echo "Core ready"

# Run all migrations explicitly (idempotent — safe to repeat)
docker exec docker-yagye_core-1 \
  /app/bin/yagye_core eval "YagyeCore.Release.migrate()"
```

### Step 5 — Seed Core data

The seeds file lives inside the OTP release at a versioned path.
Use `rpc` (not `eval`) so the seeds run inside the already-started app process
where the Repo is running:

```bash
docker exec docker-yagye_core-1 \
  /app/bin/yagye_core rpc \
  'Code.require_file("/app/lib/yagye_core-0.1.0/priv/repo/seeds.exs")'
```

This creates: ops users, a pricing plan (name: "Standard GHS", activated, `is_default: true`),
PSP provider records, and simulator credentials. It does **not** create any merchant
accounts — merchants are created via the registration flow. The seed sets `is_default`
directly (bypassing the portal maker-checker workflow) — this is intentional for
infrastructure bootstrap. All subsequent default changes go through maker-checker in the portal.

> **Path note:** The `0.1.0` version segment matches `mix.exs`. Update the path if
> the app version changes.

### Step 6 — Bootstrap the Portal database

The portal's server does **not** run migrations or load schemas at boot. You must
do this explicitly on every fresh database. Run these commands against the already-
running portal container (started by step 7, or via a one-off container):

```bash
# Start Portal first so the container exists
docker compose -f infra/docker/docker-compose.yml up -d yagye_portal

# Load the main schema (needs the env var — production guard)
docker exec -e DISABLE_DATABASE_ENVIRONMENT_CHECK=1 docker-yagye_portal-1 \
  bin/rails db:schema:load

# Run any migrations not yet captured in schema.rb
docker exec docker-yagye_portal-1 bin/rails db:migrate

# Load the three auxiliary schemas (NOT covered by db:schema:load)
docker exec docker-yagye_portal-1 \
  bin/rails runner "load Rails.root.join('db/cache_schema.rb')"
docker exec docker-yagye_portal-1 \
  bin/rails runner "load Rails.root.join('db/cable_schema.rb')"
docker exec docker-yagye_portal-1 \
  bin/rails runner "load Rails.root.join('db/queue_schema.rb')"

# Seed ops users, roles, and permissions
docker exec -e DISABLE_DATABASE_ENVIRONMENT_CHECK=1 docker-yagye_portal-1 \
  bin/rails db:seed
```

> **Critical gotcha — the four-schema trap.** Rails uses separate schema files for
> Solid Queue (`queue_schema.rb`), Solid Cable (`cable_schema.rb`), and the cache
> store (`cache_schema.rb`). `db:schema:load` only loads `schema.rb`. Missing any
> of these causes a crash-loop on startup:
>
> ```
> PG::UndefinedTable: ERROR:  relation "solid_queue_recurring_tasks" does not exist
> PG::UndefinedTable: ERROR:  relation "solid_cache_entries" does not exist
> ```
>
> **Order matters:** load cache, cable, queue schemas AFTER `db:schema:load` (and
> AFTER `db:migrate`). `db:schema:load` truncates and recreates, wiping any schemas
> you loaded before it.

> **`DISABLE_DATABASE_ENVIRONMENT_CHECK=1`** is required for `db:schema:load` and
> `db:seed` because the container runs in `RAILS_ENV=production`. Pass it via
> `docker exec -e` as shown above. It is NOT needed for `db:migrate` or `runner`.

### Step 7 — Start remaining services

```bash
docker compose -f infra/docker/docker-compose.yml up -d \
  yagye_simulator yagye_checkout
```

Simulator and Checkout each run `Release.migrate()` at startup — same race risk
as Core. If simulator endpoints return errors immediately after boot, run their
migrate eval the same way as Core (substituting the service name and binary path).

---

## After a code change

### Elixir services (Core, Simulator, Checkout)

```bash
docker compose build yagye_core        # or yagye_simulator / yagye_checkout
docker compose up -d yagye_core        # recreates the container from the new image
```

Migrations in `priv/repo/migrations/` run automatically at container start via
`Release.migrate()`. No separate migration step needed.

### Portal (Rails)

```bash
docker compose build yagye_portal
docker compose up -d yagye_portal
```

If the change includes new migrations, run them before starting:

```bash
docker compose run --rm yagye_portal bin/rails db:migrate
docker compose up -d yagye_portal
```

---

## Full database reset (local only)

The cleanest reset is a volume wipe — same as a fresh deployment. Follow the
full fresh-start sequence above. The short version:

```bash
# 1. Stop everything and wipe data volumes
docker compose -f infra/docker/docker-compose.yml down
docker volume rm docker_postgres_data docker_redpanda_data \
                 docker_rabbitmq_data docker_redis_data

# 2. Start infra; wait for Postgres
docker compose -f infra/docker/docker-compose.yml up -d \
  db redpanda rabbitmq redis floci mailpit alloy
until docker compose -f infra/docker/docker-compose.yml ps db \
  | grep -q "healthy"; do sleep 2; done

# 3. Start Core; run migrations explicitly; seed
docker compose -f infra/docker/docker-compose.yml up -d yagye_core
until docker compose -f infra/docker/docker-compose.yml ps yagye_core \
  | grep -q "healthy"; do sleep 2; done
docker exec docker-yagye_core-1 \
  /app/bin/yagye_core eval "YagyeCore.Release.migrate()"
docker exec docker-yagye_core-1 \
  /app/bin/yagye_core rpc \
  'Code.require_file("/app/lib/yagye_core-0.1.0/priv/repo/seeds.exs")'

# 4. Start Portal; load schemas; migrate; seed
docker compose -f infra/docker/docker-compose.yml up -d yagye_portal
docker exec -e DISABLE_DATABASE_ENVIRONMENT_CHECK=1 docker-yagye_portal-1 \
  bin/rails db:schema:load
docker exec docker-yagye_portal-1 bin/rails db:migrate
docker exec docker-yagye_portal-1 \
  bin/rails runner "load Rails.root.join('db/cache_schema.rb')"
docker exec docker-yagye_portal-1 \
  bin/rails runner "load Rails.root.join('db/cable_schema.rb')"
docker exec docker-yagye_portal-1 \
  bin/rails runner "load Rails.root.join('db/queue_schema.rb')"
docker exec -e DISABLE_DATABASE_ENVIRONMENT_CHECK=1 docker-yagye_portal-1 \
  bin/rails db:seed

# 5. Start Simulator and Checkout
docker compose -f infra/docker/docker-compose.yml up -d \
  yagye_simulator yagye_checkout
```

---

## Diagnostic checks

### Is a service healthy?

```bash
docker compose ps                      # check State column; "(healthy)" = passing
docker compose logs --tail=50 yagye_portal  # most useful for crash-loop diagnosis
```

### Which image is a container running?

```bash
docker inspect yagye_portal --format '{{.Image}}'
```

If the image hash doesn't match what `docker compose build` just produced, the
container is running stale code. Run `docker compose up -d <service>` to recreate it.

### Portal won't start — missing table

```bash
docker compose logs yagye_portal | grep "UndefinedTable\|does not exist"
```

If you see `solid_queue_recurring_tasks` or any `solid_queue_*` table missing,
the queue schema was not loaded. Run:

```bash
docker compose stop yagye_portal
docker compose run --rm yagye_portal \
  bin/rails runner "load Rails.root.join('db/queue_schema.rb')"
docker compose up -d yagye_portal
```

### Core seeds didn't create what you expected

Seeds are idempotent — re-running is safe. Check output for `already exists`
messages. If you see `Dev Merchant not found — skipping assignment`, that is
expected — the Dev Merchant block was removed; merchants are created via the
registration API.

### Simulator has stale migration state

The Simulator uses a separate DB (`gateway_simulator_dev`). If you added a
migration to `apps/yagye_simulator/priv/repo/migrations/` and rebuilt the image,
the migration runs at next container start. To confirm it ran:

```bash
docker compose logs yagye_simulator | grep "Running migrations\|migrated"
```

---

## Production-specific notes

### Never use `db:schema:load` in production — use `db:migrate`

Schema load is a shortcut for local dev. In production, always run:

```bash
bin/rails db:migrate
```

This applies migrations incrementally and handles the auxiliary schemas via
their own migration files (Solid Queue ships Rails migrations that track the
queue schema version).

### MTN MoMo sandbox credentials — seed Floci before first run

MTN credentials are stored in Floci (the local AWS Secrets Manager emulator), not
in `encrypted_payload`. After the Core seeds have run, push the credentials with:

```bash
cd apps/yagye_core
source ../../.env   # or export vars manually — see below
mix yagye.secrets.setup
```

The task reads these environment variables (set them in `.env` at the repo root):

| Variable | Description |
|---|---|
| `MTN_SANDBOX_SUBSCRIPTION_KEY` | Collections product subscription key (Ocp-Apim-Subscription-Key) |
| `MTN_SANDBOX_DISBURSEMENT_SUBSCRIPTION_KEY` | Disbursements product subscription key — **separate product, different key** |
| `MTN_SANDBOX_API_USER_ID` | API user UUID (shared between Collections and Disbursements in sandbox) |
| `MTN_SANDBOX_API_KEY` | API key paired with the API user UUID |

Obtain all four values from [momodeveloper.mtn.com](https://momodeveloper.mtn.com):
subscribe to both the **Collections** and **Disbursements** products to get their
respective subscription keys. The API user is provisioned once and can be shared
across both products.

> **If you skip this step**, sandbox payouts will return a token 401 error because
> the disbursements subscription key will default to the collections key, which is
> rejected by the Disbursements token endpoint.

---

### Rotate every `dev_*` secret before production

The `docker-compose.yml` contains placeholder secrets:

| Variable | Action required |
|---|---|
| `SECRET_KEY_BASE` | Generate: `mix phx.gen.secret` (Elixir) / `rails secret` (Rails) |
| `CORE_PORTAL_SERVICE_SECRET` | Generate a random 64-char string |
| `CORE_CHECKOUT_SERVICE_SECRET` | Generate a random 64-char string |
| `ACTIVE_RECORD_ENCRYPTION_*` | Generate via `bin/rails db:encryption:init` |
| `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` | Replace with real IAM credentials |

### AR encryption keys are required for portal boot

The portal encrypts `otp_secret` (TOTP tokens) using Active Record Encryption.
If `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY`,
or `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` are missing or wrong, the
portal will refuse to start. Generate fresh values in production:

```bash
bin/rails db:encryption:init
```

Store the output in your secrets manager (AWS Secrets Manager, etc.). These keys
must remain stable for the lifetime of the database — rotating them without a
re-encryption pass will make all existing TOTP secrets unreadable, locking every
user out of MFA.

### Portal command in production uses Thruster

The local `docker-compose.yml` overrides the portal `command:` to run Puma
directly (`["./bin/rails", "server"]`) with `PORT=80`, bypassing Thruster. The
production Dockerfile `CMD` runs `./bin/thrust ./bin/rails server` as intended.
Do not carry the local override into production.

---

## Quick reference

```
# Rebuild one service after a code change
docker compose build <service> && docker compose up -d <service>

# Check all service health
docker compose ps

# Tail logs for a crashing service
docker compose logs -f <service>

# Portal: load a missing schema file without dropping the DB
docker compose run --rm yagye_portal \
  bin/rails runner "load Rails.root.join('db/<name>_schema.rb')"

# Core: run seeds via rpc (requires running app; idempotent)
docker exec docker-yagye_core-1 \
  /app/bin/yagye_core rpc \
  'Code.require_file("/app/lib/yagye_core-0.1.0/priv/repo/seeds.exs")'

# Check which migrations have run (Portal)
docker compose run --rm yagye_portal bin/rails db:migrate:status
```
