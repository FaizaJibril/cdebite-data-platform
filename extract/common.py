"""Shared helpers for every extractor: AWS sessions, raw-layer writes, watermarks."""

from __future__ import annotations

import io
import json
import logging
import os
import re
from datetime import datetime, timezone

import boto3
import pandas as pd
from dotenv import load_dotenv

load_dotenv()

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")

RAW_BUCKET = os.environ.get("RAW_BUCKET", "")
REGION = os.environ.get("AWS_DEFAULT_REGION", "eu-central-1")

# Two AWS accounts:
#   SOURCE_AWS_PROFILE -> bootcamp account (read capstone S3 + SSM)
#   TARGET_AWS_PROFILE -> personal account (write the raw data lake)
SOURCE_PROFILE = os.environ.get("SOURCE_AWS_PROFILE", "cde")
TARGET_PROFILE = os.environ.get("TARGET_AWS_PROFILE", "personal")


def session(profile: str | None) -> boto3.Session:
    """Use a named profile locally; fall back to env-var credentials (e.g. in Docker/CI)."""
    if profile and profile in boto3.Session().available_profiles:
        return boto3.Session(profile_name=profile, region_name=REGION)
    return boto3.Session(region_name=REGION)


def source_session() -> boto3.Session:
    return session(SOURCE_PROFILE)


def target_session() -> boto3.Session:
    return session(TARGET_PROFILE)


def to_snake_case(name: str) -> str:
    """'Promo Code ' -> 'promo_code', 'avgPrepTime' -> 'avg_prep_time'."""
    name = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", str(name).strip())
    name = re.sub(r"[^0-9a-zA-Z]+", "_", name)
    return name.strip("_").lower()


def add_metadata(df: pd.DataFrame, source: str, run_id: str) -> pd.DataFrame:
    """Every raw row records where it came from and when it was loaded."""
    df = df.copy()
    df["_source"] = source
    df["_run_id"] = run_id
    df["_loaded_at"] = datetime.now(timezone.utc)
    return df


def write_raw_parquet(df: pd.DataFrame, source: str, entity: str, run_id: str, load_date: str) -> str:
    """Write one Parquet file to s3://RAW_BUCKET/raw/<source>/<entity>/load_date=.../<run_id>.parquet.

    The key is deterministic per (entity, load_date, run_id), so re-running the same
    run overwrites the same file instead of duplicating data (idempotency).
    """
    key = f"raw/{source}/{entity}/load_date={load_date}/{run_id}.parquet"
    buf = io.BytesIO()
    df.to_parquet(buf, index=False, engine="pyarrow")
    target_session().client("s3").put_object(Bucket=RAW_BUCKET, Key=key, Body=buf.getvalue())
    logging.getLogger("raw").info("wrote %s rows -> s3://%s/%s", len(df), RAW_BUCKET, key)
    return key


# --- Watermarks: remember how far each incremental load got -----------------


def _state_key(source: str, entity: str) -> str:
    return f"_state/{source}/{entity}.json"


def read_state(source: str, entity: str) -> dict:
    s3 = target_session().client("s3")
    try:
        obj = s3.get_object(Bucket=RAW_BUCKET, Key=_state_key(source, entity))
        return json.loads(obj["Body"].read())
    except s3.exceptions.NoSuchKey:
        return {}


def write_state(source: str, entity: str, state: dict) -> None:
    target_session().client("s3").put_object(
        Bucket=RAW_BUCKET,
        Key=_state_key(source, entity),
        Body=json.dumps(state, default=str).encode(),
    )
