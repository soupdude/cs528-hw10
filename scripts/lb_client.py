#!/usr/bin/env python3
"""HW8-style load-balancer client and failover analyser (Python standard library only).

run      send one request every --interval seconds, each on a NEW connection, with the
         same headers as the course http-client, and print the zone that answered.
         Every result is also written to a CSV for analysis.
analyze  report backend ratios, errors/timeouts and the failover time from that CSV.

  python3 lb_client.py run --url http://LB_IP --duration 120 --csv results/failover.csv
  python3 lb_client.py analyze --csv results/failover.csv --stop-time 1765200000.123 --stopped-zone us-central1-b
"""
import argparse
import csv
import http.client
import json
import random
import sys
import time
from collections import Counter
from datetime import datetime
from urllib.parse import urlsplit

COUNTRIES = ["Canada", "Germany", "Japan", "Brazil", "India", "France", "Kenya",
             "Mexico", "Spain", "United Kingdom", "United States of America (USA)"]
GENDERS = ["Male", "Female"]
AGES = ["0-16", "17-25", "26-35", "36-45", "46-55", "56-65", "66-75", "76+"]
INCOMES = ["0-10k", "10k-20k", "20k-40k", "40k-60k", "60k-100k", "100k-150k",
           "150k-250k", "250k+"]


def stamp(t):
    return datetime.fromtimestamp(t).strftime("%H:%M:%S.%f")[:-3]


def one_request(host, port, timeout, rng):
    path = f"/12k-files/{rng.randrange(12000)}.html"
    headers = {
        "X-country": rng.choice(COUNTRIES),
        "X-client-IP": ".".join(str(rng.randrange(1, 255)) for _ in range(4)),
        "X-gender": rng.choice(GENDERS),
        "X-age": rng.choice(AGES),
        "X-income": rng.choice(INCOMES),
        "X-time": datetime.now().strftime("%Y-%m-%d %H:00:00"),
        "Connection": "close",
    }
    start = time.time()
    conn = http.client.HTTPConnection(host, port, timeout=timeout)
    try:
        conn.request("GET", path, headers=headers)
        resp = conn.getresponse()
        resp.read()
        return start, path, str(resp.status), resp.getheader("X-Zone", "?"), \
            resp.getheader("X-Server", "?"), time.time() - start, ""
    except Exception as e:  # timeout, connection refused/reset, ...
        kind = "timeout" if "timed out" in str(e).lower() else type(e).__name__
        return start, path, "ERR", "-", "-", time.time() - start, f"{kind}: {e}"
    finally:
        conn.close()


def run(args):
    u = urlsplit(args.url)
    host, port = u.hostname, u.port or 80
    rng = random.Random(args.seed)
    end = time.time() + args.duration
    out = open(args.csv, "w", newline="") if args.csv else None
    writer = csv.writer(out) if out else None
    if writer:
        writer.writerow(["epoch", "time", "path", "status", "zone", "server", "latency_s", "error"])
    zones = Counter()
    try:
        while time.time() < end:
            t0 = time.time()
            start, path, status, zone, server, lat, err = one_request(host, port, args.timeout, rng)
            zones[zone if status != "ERR" else "ERROR"] += 1
            line = f"{stamp(start)}  {status:>3}  zone={zone:<15} server={server:<12} {lat*1000:7.1f} ms  {path}"
            print(line + (f"  {err}" if err else ""), flush=True)
            if writer:
                writer.writerow([f"{start:.3f}", stamp(start), path, status, zone, server,
                                 f"{lat:.3f}", err])
                out.flush()
            time.sleep(max(0.0, args.interval - (time.time() - t0)))
    except KeyboardInterrupt:
        pass
    finally:
        if out:
            out.close()
    total = sum(zones.values())
    print("\nResponses by backend zone:")
    for z, n in sorted(zones.items()):
        print(f"  {z:<15} {n:5d}  ({n / total:.0%})")


def analyze(args):
    rows = list(csv.DictReader(open(args.csv)))
    for r in rows:
        r["epoch"] = float(r["epoch"])
    t0 = args.stop_time
    before = [r for r in rows if r["epoch"] < t0]
    after = [r for r in rows if r["epoch"] >= t0]
    bad = lambda r: r["status"] != "200"
    print(f"Requests: {len(rows)} total, {len(before)} before the stop, {len(after)} after")
    print(f"Stop command issued at {stamp(t0)} for the VM in {args.stopped_zone}")

    print("\nBefore the stop (both backends):")
    for z, n in sorted(Counter(r["zone"] for r in before).items()):
        print(f"  {z:<15} {n:5d}  ({n / max(1, len(before)):.0%})")

    errs = [r for r in after if bad(r)]
    stale = [r for r in after if r["zone"] == args.stopped_zone]
    print(f"\nAfter the stop: {len(errs)} errors/timeouts, "
          f"{len(stale)} responses still from {args.stopped_zone}")
    for r in errs:
        print(f"  {r['time']}  {r['status']}  {r['error']}")

    # Failover is complete at the first request after the last error and after the last
    # response from the stopped zone; from there on only the surviving backend answers.
    marks = [r["epoch"] for r in errs + stale]
    last_mark = max(marks) if marks else t0
    done = next((r for r in after if r["epoch"] > last_mark), None)
    if done is None:
        print("\nFailover not observed: the run ended before traffic settled. Run longer.")
        return 1
    elapsed = done["epoch"] - t0
    print(f"\nLast response from {args.stopped_zone}: {stamp(max(r['epoch'] for r in stale)) if stale else 'none after the stop'}")
    if errs:
        print(f"First error: {errs[0]['time']}   Last error: {errs[-1]['time']}   "
              f"Error window: {errs[-1]['epoch'] - errs[0]['epoch']:.1f} s")
    print(f"Traffic settled on {done['zone']} at {done['time']}: "
          f"failover took {elapsed:.1f} s after the stop command")
    print(f"HW8 target (< 60 s): {'MET' if elapsed < 60 else 'NOT MET'}")

    settled = [r for r in after if r["epoch"] >= done["epoch"]]
    print(f"\nAfter failover: {len(settled)} requests, "
          f"{sum(r['status'] == '200' for r in settled)} OK, all from: "
          f"{', '.join(sorted({r['zone'] for r in settled}))}")
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run")
    r.add_argument("--url", required=True)
    r.add_argument("--interval", type=float, default=0.5)
    r.add_argument("--timeout", type=float, default=2.0)
    r.add_argument("--duration", type=float, default=60)
    r.add_argument("--seed", type=int, default=528)
    r.add_argument("--csv")
    a = sub.add_parser("analyze")
    a.add_argument("--csv", required=True)
    a.add_argument("--stop-time", type=float, required=True)
    a.add_argument("--stopped-zone", required=True)
    args = ap.parse_args()
    sys.exit(run(args) if args.cmd == "run" else analyze(args))


if __name__ == "__main__":
    main()
