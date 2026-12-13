"""Extract Supabase Postgres tables to the raw S3 layer, incrementally.

- DB credentials are read at runtime from SSM Parameter Store (never stored in code).
- Each table has a watermark column; only rows changed since the last successful
  run are pulled. The watermark is saved only after the file is written, so a
  failed run is simply retried from the same point.
"""

from __future__ import annotations

import argparse
import json
import logging
import os
from datetime import datetime, timezone

import pandas as pd
import psycopg2

from extract.common import add_metadata, read_state, source_session, write_raw_parquet, write_state

log = logging.getLogger("postgres_extract")

SSM_PARAM = os.environ.get("SUPABASE_SSM_PARAM", "/production/supabase/database/credentials")
SOURCE = "postgres"
DB_SCHEMA = os.environ.get("SUPABASE_SCHEMA", "cde_capstone_project")

# table -> column used for incremental loads (tables without updated_at use created_at)
TABLES = {
    "users": "updated_at",
    "restaurants": "updated_at",
    "orders": "updated_at",
    "order_items": "created_at",
    "payments": "updated_at",
    "couriers": "created_at",
}


def get_db_credentials() -> dict:
    ssm = source_session().client("ssm")
    value = ssm.get_parameter(Name=SSM_PARAM, WithDecryption=True)["Parameter"]["Value"]
    creds = json.loads(value)
    # Accept the common key spellings so we don't depend on one exact format.
    return {
        "host": creds.get("host") or creds.get("hostname"),
        "port": int(creds.get("port", 5432)),
        "dbname": creds.get("dbname")
        or creds.get("database_name")
        or creds.get("database")
        or creds.get("db_name")
        or "postgres",
        "user": creds.get("user") or creds.get("username"),
        "password": creds.get("password"),
        "sslmode": "require",
    }


def extract_table(conn, table: str, watermark_col: str, run_id: str, load_date: str) -> int:
    state = read_state(SOURCE, table)
    last = state.get("watermark")

    if last:
        query = f'SELECT * FROM "{DB_SCHEMA}"."{table}" WHERE "{watermark_col}" > %s ORDER BY "{watermark_col}"'
        df = pd.read_sql_query(query, conn, params=(last,))
    else:  # first run = full load
        df = pd.read_sql_query(f'SELECT * FROM "{DB_SCHEMA}"."{table}"', conn)

    if df.empty:
        log.info("%s: no new rows since %s", table, last)
        return 0

    new_watermark = pd.to_datetime(df[watermark_col], utc=True, errors="coerce").max()
    # Raw layer stays raw: cast everything to string so messy values are never lost
    # to a failed type conversion. Typing/cleaning happens in dbt.
    df = df.astype("string")
    df = add_metadata(df, f"supabase.{table}", run_id)
    write_raw_parquet(df, SOURCE, table, run_id, load_date)

    write_state(SOURCE, table, {"watermark": new_watermark.isoformat(), "last_run_id": run_id})
    return len(df)


def main(tables: list[str], run_id: str, load_date: str) -> None:
    conn = psycopg2.connect(**get_db_credentials())
    try:
        for table in tables:
            rows = extract_table(conn, table, TABLES[table], run_id, load_date)
            log.info("%s: %s rows extracted", table, rows)
    finally:
        conn.close()


if __name__ == "__main__":
    now = datetime.now(timezone.utc)
    p = argparse.ArgumentParser()
    p.add_argument("--tables", nargs="*", default=list(TABLES))
    p.add_argument("--run-id", default=now.strftime("manual__%Y%m%dT%H%M%S"))
    p.add_argument("--load-date", default=now.strftime("%Y-%m-%d"))
    a = p.parse_args()
    main(a.tables, a.run_id, a.load_date)
