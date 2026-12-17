import os
import sys
from pathlib import Path

import psycopg2

SQL_DIR = Path(__file__).resolve().parent.parent / "sql"


def get_conn():
    return psycopg2.connect(
        host=os.environ.get("POSTGRES_HOST", "localhost"),
        port=int(os.environ.get("POSTGRES_PORT", "5432")),
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"],
        dbname=os.environ["POSTGRES_DB"],
    )


def main() -> None:
    build_sql = (SQL_DIR / "build_marts.sql").read_text(encoding="utf-8")
    check_sql = (SQL_DIR / "check_marts.sql").read_text(encoding="utf-8")

    with get_conn() as conn:
        with conn.cursor() as cur:
            cur.execute(build_sql)
            print("Marts built: dm.products_detail, dm.category_summary")

            cur.execute(check_sql)
            checks = cur.fetchall()

    failed = []
    for name, cnt in checks:
        status = "PASS" if cnt == 0 else "FAIL"
        print(f"[{status}] {name}: failed_rows={cnt}")
        if cnt > 0:
            failed.append((name, cnt))

    if failed:
        print(f"Checks failed: {failed}", file=sys.stderr)
        sys.exit(1)

    print("All mart checks passed.")


if __name__ == "__main__":
    main()
