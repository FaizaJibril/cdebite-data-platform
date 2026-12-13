"""Copy partitioned Parquet (app_events, driver_gps_pings) from the bootcamp S3
bucket into our raw layer.

- Discovers partitions (year=/month=/day=) under each entity prefix.
- Tracks which source files were already loaded (by key + ETag), so re-runs skip
  them, and late-arriving files in old partitions are still picked up.
"""

from __future__ import annotations

import argparse
import io
import logging
import os
from datetime import datetime, timezone

import pandas as pd

from extract.common import add_metadata, read_state, source_session, to_snake_case, write_raw_parquet, write_state

log = logging.getLogger("s3_events_extract")

SOURCE_BUCKET = os.environ.get("SOURCE_BUCKET", "cde-capstone-project")
SOURCE_PREFIX = os.environ.get("SOURCE_PREFIX", "cdebite/")
SOURCE = "s3_events"
ENTITIES = ["app_events", "driver_gps_pings"]


def list_parquet_keys(s3, prefix: str) -> dict[str, str]:
    """Return {key: etag} for every .parquet object under prefix."""
    out = {}
    for page in s3.get_paginator("list_objects_v2").paginate(Bucket=SOURCE_BUCKET, Prefix=prefix):
        for obj in page.get("Contents", []):
            if obj["Key"].endswith(".parquet"):
                out[obj["Key"]] = obj["ETag"]
    return out


def find_entity_prefix(s3, entity: str) -> str:
    """Folder naming in the source bucket may vary in case; match case-insensitively."""
    resp = s3.list_objects_v2(Bucket=SOURCE_BUCKET, Prefix=SOURCE_PREFIX, Delimiter="/")
    for p in resp.get("CommonPrefixes", []):
        if p["Prefix"].rstrip("/").split("/")[-1].lower() == entity:
            return p["Prefix"]
    return f"{SOURCE_PREFIX}{entity}/"


def extract_entity(entity: str, run_id: str, load_date: str) -> int:
    s3 = source_session().client("s3")
    prefix = find_entity_prefix(s3, entity)
    state = read_state(SOURCE, entity)
    seen: dict[str, str] = state.get("loaded_files", {})

    all_files = list_parquet_keys(s3, prefix)
    new_files = {k: e for k, e in all_files.items() if seen.get(k) != e}
    log.info("%s: %s files in source, %s new/changed", entity, len(all_files), len(new_files))
    if not new_files:
        return 0

    frames = []
    for key in sorted(new_files):
        body = s3.get_object(Bucket=SOURCE_BUCKET, Key=key)["Body"].read()
        df = pd.read_parquet(io.BytesIO(body))
        df.columns = [to_snake_case(c) for c in df.columns]
        df["_source_file"] = key
        frames.append(df)

    df = pd.concat(frames, ignore_index=True)
    # Nested JSON/struct columns (e.g. event_properties) are kept as JSON strings.
    for col in df.columns:
        if df[col].map(lambda v: isinstance(v, (dict, list))).any():
            df[col] = df[col].map(lambda v: pd.io.json.dumps(v) if isinstance(v, (dict, list)) else v)
    df = add_metadata(df, f"s3.{entity}", run_id)
    write_raw_parquet(df, SOURCE, entity, run_id, load_date)

    seen.update(new_files)
    write_state(SOURCE, entity, {"loaded_files": seen, "last_run_id": run_id})
    return len(df)


if __name__ == "__main__":
    now = datetime.now(timezone.utc)
    p = argparse.ArgumentParser()
    p.add_argument("--entities", nargs="*", default=ENTITIES)
    p.add_argument("--run-id", default=now.strftime("manual__%Y%m%dT%H%M%S"))
    p.add_argument("--load-date", default=now.strftime("%Y-%m-%d"))
    a = p.parse_args()
    for ent in a.entities:
        log.info("%s: %s rows extracted", ent, extract_entity(ent, a.run_id, a.load_date))
