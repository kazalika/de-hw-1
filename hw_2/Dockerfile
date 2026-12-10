FROM apache/airflow:2.11.0-python3.11

USER root
RUN python -m venv /opt/dbt-venv \
    && /opt/dbt-venv/bin/pip install --no-cache-dir dbt-core==1.9.8 dbt-postgres==1.9.1 \
    && mkdir -p /var/dbt/target /var/dbt/logs \
    && chown -R airflow:root /var/dbt

ENV DBT_PROFILES_DIR=/opt/airflow/dbt \
    DBT_SEND_ANONYMOUS_USAGE_STATS=false
USER airflow
