"""Load raw Parquet from S3 into Snowflake RAW tables.

Each raw table has the same shape:
    record      VARIANT    -- the whole source row
    _file       STRING     -- S3 file it came from
    _copied_at  TIMESTAMP  -- when Snowflake loaded it

Storing VARIANT means a new/renamed column in a source never breaks the load;
dbt staging models pick out and type the columns. Snowflake's COPY INTO keeps
load history per file, so files already loaded are skipped (idempotent).
"""

from __future__ import annotations

import logging
import os

import snowflake.connector
from dotenv import load_dotenv

load_dotenv()
log = logging.getLogger("snowflake_load")
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")

STAGE = "CDEBITE.RAW.RAW_LAKE_STAGE"  # external stage on s3://<raw bucket>/raw/ (Terraform)

# Snowflake table name -> S3 prefix under raw/
ENTITIES = {
    "SUPABASE_USERS": "postgres/users/",
    "SUPABASE_RESTAURANTS": "postgres/restaurants/",
    "SUPABASE_ORDERS": "postgres/orders/",
    "SUPABASE_ORDER_ITEMS": "postgres/order_items/",
    "SUPABASE_PAYMENTS": "postgres/payments/",
    "SUPABASE_COURIERS": "postgres/couriers/",
    "EVENTS_APP_EVENTS": "s3_events/app_events/",
    "EVENTS_DRIVER_GPS_PINGS": "s3_events/driver_gps_pings/",
    "SHEETS_COURIER_SHIFTS": "google_sheets/courier_shifts/",
    "SHEETS_PROMOS": "google_sheets/promos/",
    "SHEETS_COMMISSION_CONTRACTS": "google_sheets/commission_contracts/",
    "SHEETS_SUPPORT_REFUNDS": "google_sheets/support_refunds/",
}


def connect():
    return snowflake.connector.connect(
        account=os.environ["SNOWFLAKE_ACCOUNT"],
        user=os.environ["SNOWFLAKE_USER"],
        authenticator="SNOWFLAKE_JWT",
        private_key_file=os.environ["SNOWFLAKE_PRIVATE_KEY_PATH"],
        role=os.environ.get("SNOWFLAKE_ROLE", "CDEBITE_LOADER"),
        warehouse=os.environ.get("SNOWFLAKE_WAREHOUSE", "CDEBITE_WH"),
        database="CDEBITE",
        schema="RAW",
    )


def main() -> None:
    with connect() as conn, conn.cursor() as cur:
        for table, prefix in ENTITIES.items():
            cur.execute(
                f"CREATE TABLE IF NOT EXISTS RAW.{table} (record VARIANT, _file STRING, _copied_at TIMESTAMP_NTZ)"
            )
            cur.execute(
                f"""
                COPY INTO RAW.{table} (record, _file, _copied_at)
                FROM (SELECT $1, METADATA$FILENAME, CURRENT_TIMESTAMP() FROM @{STAGE}/{prefix})
                FILE_FORMAT = (TYPE = PARQUET)
                PATTERN = '.*[.]parquet'
                ON_ERROR = ABORT_STATEMENT
                """
            )
            results = cur.fetchall()
            # One row per file; a single-column row means "0 files processed".
            loaded = sum(1 for r in results if len(r) > 1 and r[1] == "LOADED")
            log.info("%s: %s new file(s) loaded", table, loaded)


if __name__ == "__main__":
    main()
