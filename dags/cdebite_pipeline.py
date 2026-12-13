"""CDEBite daily pipeline: extract -> raw S3 -> Snowflake -> dbt (models + tests).

Best practices covered:
- Retries with exponential backoff on every task.
- Failure alert (Slack webhook) via on_failure_callback.
- Idempotency: each task writes files keyed by the Airflow run_id; Snowflake COPY
  skips files it has already loaded; dbt models are incremental/merge.
- Incremental processing: watermarks (Postgres) and loaded-file manifests (S3).
- max_active_runs=1 so two runs never move the same watermark at once.
"""

from __future__ import annotations

import json
import logging
import os
import urllib.request
from datetime import datetime, timedelta

from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import DAG
from airflow.sdk.definitions.taskgroup import TaskGroup

PROJECT_DIR = os.environ.get("PROJECT_DIR", "/opt/airflow/project")
DBT_BIN = os.environ.get("DBT_BIN", "/opt/dbt-venv/bin/dbt")
DBT_DIR = f"{PROJECT_DIR}/dbt"

# Same run_id/load_date for every task in a run -> deterministic S3 keys.
# Airflow 3: manual runs have no logical date ({{ ds }} is undefined), but every run
# has run_after, so the load date comes from that.
RUN_ARGS = (
    '--run-id "{{ run_id | replace(":", "_") | replace("+", "_") }}" '
    "--load-date \"{{ dag_run.run_after.strftime('%Y-%m-%d') }}\""
)


def notify_failure(context) -> None:
    """Post a short failure message to Slack (if SLACK_WEBHOOK_URL is set); always log it."""
    ti = context["task_instance"]
    text = (
        f":red_circle: *CDEBite pipeline failed*\n"
        f"DAG: `{ti.dag_id}`  Task: `{ti.task_id}`  Try: {ti.try_number}\n"
        f"Run: `{context['run_id']}`"
    )
    logging.error(text)
    url = os.environ.get("SLACK_WEBHOOK_URL")
    if url:
        req = urllib.request.Request(
            url, data=json.dumps({"text": text}).encode(), headers={"Content-Type": "application/json"}
        )
        urllib.request.urlopen(req, timeout=10)


default_args = {
    "owner": "data-engineering",
    "retries": 3,
    "retry_delay": timedelta(minutes=2),
    "retry_exponential_backoff": True,
    "max_retry_delay": timedelta(minutes=20),
    "on_failure_callback": notify_failure,
}

with DAG(
    dag_id="cdebite_daily_pipeline",
    description="Extract Supabase, S3 events and Google Sheets; load Snowflake; build and test dbt models",
    start_date=datetime(2026, 12, 1),
    schedule="@daily",
    catchup=False,
    max_active_runs=1,
    default_args=default_args,
    tags=["cdebite", "elt"],
) as dag:
    with TaskGroup("extract") as extract:
        BashOperator(
            task_id="supabase_postgres",
            bash_command=f"cd {PROJECT_DIR} && python -m extract.postgres_extract {RUN_ARGS}",
        )
        BashOperator(
            task_id="s3_events",
            bash_command=f"cd {PROJECT_DIR} && python -m extract.s3_events_extract {RUN_ARGS}",
        )
        BashOperator(
            task_id="google_sheets",
            bash_command=f"cd {PROJECT_DIR} && python -m extract.sheets_extract {RUN_ARGS}",
        )

    load_snowflake = BashOperator(
        task_id="load_raw_to_snowflake",
        bash_command=f"cd {PROJECT_DIR} && python -m extract.snowflake_load",
    )

    dbt_deps = BashOperator(
        task_id="dbt_deps",
        bash_command=f"cd {DBT_DIR} && {DBT_BIN} deps",
    )

    # `dbt build` runs models and their tests in dependency order:
    # a failing test on a staging model stops the marts built on top of it.
    dbt_build = BashOperator(
        task_id="dbt_build",
        bash_command=f"cd {DBT_DIR} && {DBT_BIN} build --target prod",
    )

    extract >> load_snowflake >> dbt_deps >> dbt_build
