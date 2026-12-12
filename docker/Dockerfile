# CDEBite pipeline image: Airflow + extractors + dbt, all code baked in.
FROM apache/airflow:3.4.1-python3.12

# dbt lives in its own virtualenv so its dependencies never clash with Airflow's.
USER root
RUN python -m venv /opt/dbt-venv \
    && /opt/dbt-venv/bin/pip install --no-cache-dir "dbt-snowflake~=1.10" \
    && chown -R airflow: /opt/dbt-venv
USER airflow

COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

ENV PROJECT_DIR=/opt/airflow/project \
    DBT_BIN=/opt/dbt-venv/bin/dbt \
    DBT_PROFILES_DIR=/opt/airflow/project/dbt \
    PYTHONPATH=/opt/airflow/project

COPY --chown=airflow:0 extract/ /opt/airflow/project/extract/
COPY --chown=airflow:0 dbt/ /opt/airflow/project/dbt/
COPY --chown=airflow:0 dags/ /opt/airflow/dags/
