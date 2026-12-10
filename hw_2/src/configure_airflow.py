import json
import os
from airflow.models import Connection
from airflow.utils.session import create_session


def main() -> None:
    conn = Connection(
        conn_id="dwh_postgres",
        conn_type="postgres",
        host="postgres",
        port=5432,
        schema=os.environ["POSTGRES_DB"],
        login=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        extra=json.dumps({"connect_timeout": 10}),
    )
    with create_session() as session:
        existing = session.query(Connection).filter(Connection.conn_id == conn.conn_id).first()
        if existing is None:
            session.add(conn)
            print(f"Created connection: {conn.conn_id}")
        else:
            print(f"Connection already exists: {conn.conn_id}")


if __name__ == "__main__":
    main()
