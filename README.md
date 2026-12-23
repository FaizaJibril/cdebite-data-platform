# CDEBite Unified Data Platform

An ELT platform for **CDEBite**, an on-demand food delivery company in Lisbon, Porto, Braga and Coimbra. It brings transactional, event and operational data into one tested, modelled warehouse so the business can answer:

| Business question | Where it's answered |
|---|---|
| How profitable is each order? | `fct_orders.net_contribution_margin`, `agg_restaurant_profitability` |
| Why are deliveries late? | `fct_orders.late_delay_driver`, `agg_delivery_performance` |
| Do promo codes create repeat customers? | `agg_promo_performance` |
| Where do users drop off in the app? | `agg_funnel_daily` |
| Can the data be trusted? | 73 dbt tests, dedup and reconciliation in staging |

---

## Architecture

```mermaid
flowchart LR
    subgraph Sources
        PG[(Supabase Postgres<br/>6 tables)]
        S3SRC[(Bootcamp S3<br/>app_events, gps_pings<br/>Parquet, partitioned)]
        GS[Google Sheets<br/>4 trackers]
        SSM[AWS SSM<br/>DB credentials]
    end

    subgraph Airflow["Apache Airflow (Docker)"]
        E1[extract.supabase_postgres<br/>incremental by watermark]
        E2[extract.s3_events<br/>new/late files only]
        E3[extract.google_sheets<br/>service account]
        L[load_raw_to_snowflake<br/>COPY INTO]
        D[dbt build<br/>models + tests]
    end

    subgraph Lake["Raw layer — S3 (personal AWS, Terraform)"]
        RAW[(s3://cdebite-raw-…/raw/<br/>Parquet + _loaded_at, _source, _run_id)]
    end

    subgraph WH["Snowflake (Terraform)"]
        R[RAW<br/>VARIANT records]
        ST[STAGING<br/>clean, typed, deduped]
        INT[INTERMEDIATE<br/>business logic]
        M[MARTS<br/>star schema + aggregates]
    end

    SSM -.password.-> E1
    PG --> E1 --> RAW
    S3SRC --> E2 --> RAW
    GS --> E3 --> RAW
    RAW -->|storage integration<br/>IAM role, no keys| L --> R
    R --> D
    D --> ST --> INT --> M
    M --> BI[Analysts / BI / ML]
```

**Flow:** Airflow extracts each source into the S3 raw layer as Parquet. Snowflake reads that layer through a storage integration (an IAM role it assumes, so no AWS keys live in Snowflake). dbt then cleans, models and tests the data in three layers.

### Why ELT with a raw layer
Raw data is stored **unchanged** before any transformation. If a cleaning rule is wrong, we fix the dbt model and rebuild, without re-extracting from the sources. Raw tables store each record as a Snowflake `VARIANT`, so a new or renamed source column never breaks the load.

### Two AWS accounts
| Account | Used for | Access |
|---|---|---|
| Bootcamp | Reading sources: capstone S3 bucket, SSM DB credentials | Read-only S3 + SSM (profile `cde`) |
| Personal | Everything we build: data lake, IAM, Terraform state | Admin (profile `personal`) |

The bootcamp account does not allow provisioning IAM or other infrastructure, so all Terraform-managed resources live in the personal account.

---

## Tech stack and why

| Layer | Tool | Why |
|---|---|---|
| Orchestration | **Apache Airflow 3.4** (LocalExecutor, Docker Compose) | Required; retries, alerting, scheduling, task dependencies |
| Extraction | **Python** (pandas, pyarrow, psycopg2, boto3, gspread) | Simple, testable extractors, one per source |
| Data lake | **AWS S3**, Parquet | Cheap, durable, columnar; same cloud as the sources |
| Warehouse | **Snowflake** | Reads S3 natively via storage integration; separates storage and compute; auto-suspending warehouse keeps cost near zero |
| Transformation | **dbt Core 1.12** + dbt_utils | Version-controlled SQL, lineage, tests, docs |
| Infrastructure | **Terraform** (aws + snowflake providers) | All cloud resources as code; state in S3 with native locking |
| Packaging | **Docker** → Docker Hub | Same image runs locally, in CI and in production |
| CI/CD | **GitHub Actions** | CI: ruff, sqlfluff, terraform fmt/validate. CD: build and push image |

---

## Data model

### Layers
| Layer | Schema | Materialisation | Purpose |
|---|---|---|---|
| Staging | `STAGING` | views | One model per source table: cast types, clean text, normalise ids, deduplicate |
| Intermediate | `INTERMEDIATE` | views | Business logic: payment retries, contract in force per order, courier cost, GPS route distance |
| Marts | `MARTS` | tables / incremental | Star schema and analytics aggregates for consumers |

### Star schema
```mermaid
erDiagram
    fct_orders }o--|| dim_users : user_id
    fct_orders }o--|| dim_restaurants : restaurant_id
    fct_orders }o--o| dim_couriers : courier_id
    fct_orders }o--o| dim_promos : promo_code
    fct_orders }o--|| dim_date : order_date
    fct_order_items }o--|| fct_orders : order_id
    fct_app_events }o--o| dim_users : user_id
    fct_gps_pings }o--o| dim_couriers : courier_id
```

| Model | Grain | Notes |
|---|---|---|
| `fct_orders` | order | Timings, delay driver, payment outcome, commission, courier cost, refunds, **net contribution margin** |
| `fct_order_items` | order line | |
| `fct_app_events` | app event | **Incremental** (merge on `event_id`) |
| `fct_gps_pings` | GPS ping | **Incremental** (merge on `ping_id`), duplicates removed |
| `dim_users`, `dim_restaurants`, `dim_couriers`, `dim_promos`, `dim_date` | one row per entity | |
| `agg_delivery_performance`, `agg_promo_performance`, `agg_funnel_daily`, `agg_restaurant_profitability` | aggregates | Ready for dashboards |

### Net contribution margin (delivered orders)
```
  commission (subtotal × commission % in force on the order date)
+ delivery fee
- promo discount            (assumed funded by CDEBite)
- approved refunds          (pending refunds tracked separately)
- courier cost              (hourly rate × minutes engaged + peak bonus)
```

---

## Data quality: what was messy and how it's handled

| Issue found in the data | Handling |
|---|---|
| Promo codes in mixed case (`VIP25` / `vip25`) | Upper-cased and trimmed: 10 spellings → 5 codes |
| Payment retries (1,827 orders with 2 attempts) | `int_payments__order_summary` collapses to one row per order |
| Duplicate GPS pings (832 duplicate `ping_id`s) | Deduplicated in staging, keeping the first received |
| Refund order ids like `#C2C37A5D-…` (uppercase, `#` prefix) | `clean_id` macro → joins to orders |
| Phone numbers in many formats (`(534)272-8395x167`) | Digits only, extension split out |
| Nested JSON `event_properties` | Parsed into `cart_value`, `item_count` |
| Commission contracts with a 1-day gap (ends 16 Oct, next starts 17 Oct) | Joined on **dates**, not timestamps, so 16 Oct orders still match |
| `2099-12-31` used as "no end date" | Converted to NULL / `is_current` |
| Timestamps with and without UTC offsets | Pipeline user's Snowflake timezone is UTC; all timestamps normalised to UTC |
| 81% of deliveries fall outside rostered courier shifts | Time-based courier cost so every order is costed; `is_within_rostered_shift` exposes the gap |
| Source columns that may change | Raw tables store `VARIANT`; staging picks fields explicitly |

**Tests (73):** primary keys unique/not null, foreign-key relationships, accepted values for statuses, ranges (commission 0–100%), order-total reconciliation, every order matched to a commission contract, every delivered order costed, refunds never above order total, no future events.

---

## Pipeline best practices

| Practice | Implementation |
|---|---|
| **Idempotency** | Raw files are keyed by Airflow `run_id`, so a re-run overwrites rather than duplicates; Snowflake `COPY INTO` skips files already loaded; incremental dbt models `MERGE` on primary keys |
| **Incremental processing** | Postgres: per-table watermark on `updated_at` / `created_at`. S3: manifest of loaded files (key + ETag), so late-arriving files are still picked up. dbt: incremental facts on `_copied_at` |
| **Retries** | 3 retries per task with exponential backoff (2 → 20 min) |
| **Alerting** | `on_failure_callback` posts to Slack (`SLACK_WEBHOOK_URL`) and logs the failure |
| **Single active run** | `max_active_runs=1` so two runs never move the same watermark |
| **Least privilege** | Separate IAM user for the pipeline (raw bucket only); Snowflake roles LOADER / TRANSFORMER / ANALYST; key-pair auth for service users |
| **Secrets** | Never in git: `.env`, `credentials/`, `*.tfvars` are ignored. DB password read from SSM at runtime |

---

## Project structure

```
.
├── dags/cdebite_pipeline.py          # Airflow DAG
├── extract/
│   ├── common.py                     # S3 writes, metadata columns, watermarks
│   ├── postgres_extract.py           # Supabase → raw (incremental)
│   ├── s3_events_extract.py          # bootcamp S3 → raw (new/late files)
│   ├── sheets_extract.py             # Google Sheets → raw
│   └── snowflake_load.py             # raw S3 → Snowflake RAW (COPY INTO)
├── dbt/
│   ├── models/staging/               # supabase/, events/, sheets/
│   ├── models/intermediate/
│   ├── models/marts/core/            # facts + dimensions
│   ├── models/marts/analytics/       # aggregates
│   ├── macros/                       # cleaning helpers, schema naming
│   └── tests/                        # singular tests
├── terraform/
│   ├── bootstrap/                    # Terraform state bucket (local state)
│   ├── main/                         # S3 lake, IAM, Snowflake (remote state in S3)
│   └── snowflake_bootstrap.sql       # one-time Terraform service user
├── docker/Dockerfile
├── docker-compose.yaml               # local Airflow
├── .github/workflows/ci.yml, cd.yml
└── .env.example
```

---

## Quick look (no credentials needed)

Start Airflow from the published image ([`faiza04/cdebite-pipeline`](https://hub.docker.com/r/faiza04/cdebite-pipeline), built for Intel and Apple Silicon) to see the DAG and its tasks:
```bash
git clone https://github.com/FaizaJibril/cdebite-data-platform && cd cdebite-data-platform
cp .env.example .env
docker pull faiza04/cdebite-pipeline:latest
PIPELINE_IMAGE=faiza04/cdebite-pipeline:latest docker compose up -d --no-build
# UI: http://localhost:8080  (airflow / airflow)
```
The tasks need AWS, Snowflake and Google credentials to actually run; for a full run follow **Setup** below.

---

## Setup

### Prerequisites
Docker Desktop, Terraform ≥ 1.10, AWS CLI v2, Python 3.12+, a Snowflake account, a Google Cloud project.

### 1. Credentials (never committed)
```bash
aws configure --profile personal     # your AWS account (admin) — builds infrastructure
aws configure --profile cde          # bootcamp account — reads the sources
cp .env.example .env                 # then fill in values
```
- Google: create a service account, enable the Sheets and Drive APIs, download its JSON key to `credentials/google_service_account.json`, and share each of the 4 sheets with the service account email as Viewer.
- Snowflake: generate key pairs into `credentials/snowflake/` (`terraform_key.p8`, `pipeline_key.p8` + `.pub`):
  ```bash
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out credentials/snowflake/terraform_key.p8
  openssl rsa -in credentials/snowflake/terraform_key.p8 -pubout -out credentials/snowflake/terraform_key.pub
  # repeat for pipeline_key
  ```
  Then run `terraform/snowflake_bootstrap.sql` in Snowsight with the Terraform public key pasted in.

### 2. Infrastructure
```bash
terraform -chdir=terraform/bootstrap init && terraform -chdir=terraform/bootstrap apply
cp terraform/main/terraform.tfvars.example terraform/main/terraform.tfvars   # set your Snowflake org, account and user name
cp terraform/main/backend.hcl.example terraform/main/backend.hcl             # set your state bucket name
terraform -chdir=terraform/main init -backend-config=backend.hcl && terraform -chdir=terraform/main apply
```

### 3. Run Airflow
```bash
docker compose up -d --build
# UI: http://localhost:8080  (airflow / airflow)
```
Unpause and trigger `cdebite_daily_pipeline`.

### 4. Run pieces by hand (optional)
```bash
python -m extract.postgres_extract
python -m extract.s3_events_extract
python -m extract.sheets_extract
python -m extract.snowflake_load
cd dbt && dbt build
```

---

## CI/CD
- **CI** (`.github/workflows/ci.yml`), on every push and PR: `ruff check`, `ruff format --check`, `sqlfluff lint dbt/models`, `terraform fmt -check`, `terraform validate`.
- **CD** (`.github/workflows/cd.yml`), after CI passes on `main`: builds `docker/Dockerfile` for Intel and Apple Silicon (`linux/amd64`, `linux/arm64`) and pushes `<user>/cdebite-pipeline:latest` and `:<commit sha>` to Docker Hub. Needs repository secrets `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN`.

---

## Assumptions and limitations
- **Promo discounts are funded by CDEBite** (not the restaurant).
- **Late delivery** = placed → delivered over **60 minutes** (`late_delivery_threshold_mins` in `dbt_project.yml`).
- **Peak hours** = 12:00–14:00 and 19:00–21:00 UTC (`peak_hours`).
- **Courier cost** is time-based because the shift tracker covers only ~19% of deliveries.
- The app event stream contains only sessions that ended in an order, so true funnel drop-off can't yet be measured (see insights).
- Snowflake runs in `AWS_EU_WEST_2` (London) and the data lake in `eu-central-1` (Frankfurt); cross-region transfer at this volume costs cents.
