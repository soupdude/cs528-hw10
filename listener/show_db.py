"""Print the HW10 request tables (runs on the listener VM: `sudo hw10-show-db`).

    hw10-show-db              both tables, every row
    hw10-show-db --last 50    only the newest 50 rows of each table

Health probes are never stored, so every row is an application request.
"""
import argparse

from sqlalchemy import text

import db

REQUEST_COLS = ["id", "request_time", "method", "country", "client_ip", "gender", "age",
                "income", "is_banned", "time_of_day", "requested_file", "status_code",
                "server_zone"]
FAILED_COLS = ["id", "request_id", "request_time", "method", "country", "client_ip",
               "requested_file", "error_code", "server_zone"]


def fmt(v):
    if v is None:
        return "NULL"
    if hasattr(v, "strftime"):
        return v.strftime("%Y-%m-%d %H:%M:%S")
    return str(v)


def show(conn, table, cols, last):
    total = conn.execute(text(f"SELECT COUNT(*) FROM {table}")).scalar()
    sql = f"SELECT {', '.join(cols)} FROM {table} ORDER BY id"
    if last:
        sql = f"SELECT * FROM ({sql} DESC LIMIT {int(last)}) t ORDER BY id"
    rows = [[fmt(v) for v in r] for r in conn.execute(text(sql))]
    widths = [max(len(c), *(len(r[i]) for r in rows)) if rows else len(c)
              for i, c in enumerate(cols)]
    line = "+".join("-" * (w + 2) for w in widths)
    print(f"\n{table}: {total} rows{f' (newest {len(rows)} shown)' if last else ''}")
    print(line)
    print("|".join(f" {c:<{w}} " for c, w in zip(cols, widths)))
    print(line)
    for r in rows:
        print("|".join(f" {v:<{w}} " for v, w in zip(r, widths)))
    print(line)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--last", type=int, default=0, help="show only the newest N rows")
    args = ap.parse_args()
    with db.engine().connect() as conn:
        show(conn, "requests", REQUEST_COLS, args.last)
        show(conn, "failed_requests", FAILED_COLS, args.last)
        print("\nStatus codes in requests:")
        for code, n in conn.execute(text(
                "SELECT status_code, COUNT(*) FROM requests GROUP BY status_code ORDER BY 1")):
            print(f"  {code}: {n}")


if __name__ == "__main__":
    main()
