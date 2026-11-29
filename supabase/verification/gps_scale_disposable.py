"""Synthetic PostgreSQL microbenchmark, never an end-to-end capacity test.

Uses exact GPS RPC definitions from versioned migrations, real audited trigger
snapshots and a minimal schema. Runs against the disposable CI service only.
No Supabase HTTP, Auth refresh, Realtime, FCM or real user records.
"""
from concurrent.futures import ThreadPoolExecutor
from hashlib import md5
from pathlib import Path
from statistics import median
from time import perf_counter
import json
import math
import re

import psycopg

ROOT = Path(__file__).resolve().parents[2]
DSN = "host=127.0.0.1 port=5432 dbname=tuktuk_gps_scale_disposable user=postgres password=postgres connect_timeout=5"
TIERS = (100, 500, 1000, 5000)
WORKERS = 16
PID = "00000000-0000-0000-0000-000000000001"


def connect():
    conn = psycopg.connect(DSN, autocommit=True)
    identity = conn.execute("select current_database(), inet_server_addr()::text").fetchone()
    if identity[0] != "tuktuk_gps_scale_disposable" or identity[1] not in ("127.0.0.1/32", "127.0.0.1", "::1/128", "::1"):
        # Docker's service address is not necessarily loopback inside the container;
        # the client DSN is hard-coded to the runner's local mapped port.
        if identity[0] != "tuktuk_gps_scale_disposable":
            conn.close()
            raise RuntimeError("Not the disposable benchmark database")
    conn.execute("SET statement_timeout = '10s'")
    return conn


def rpc_definition(filename):
    source = (ROOT / "supabase" / "migrations" / filename).read_text()
    match = re.search(r"CREATE OR REPLACE FUNCTION public\.update_my_marketplace_driver_location\([\s\S]*?\$function\$;", source, re.I)
    if not match:
        raise RuntimeError(f"Missing GPS RPC in {filename}")
    return match.group()


def seed():
    with connect() as c:
        fixture = ROOT / "supabase" / "verification" / "gps_scale_disposable_fixture.sql"
        c.execute(fixture.read_text())
        c.execute("""INSERT INTO public.driver_profiles
            SELECT %s,md5('driver-'||i)::uuid,'active',now()-interval '1 day',NULL,NULL
            FROM generate_series(1,5000) i""", (PID,))
        c.execute("""INSERT INTO public.vehicles
            SELECT %s,'vehicle-'||i,'active',NULL FROM generate_series(1,5000) i""", (PID,))
        c.execute("""INSERT INTO public.driver_vehicle_assignments
            SELECT %s,md5('driver-'||i)::uuid,'vehicle-'||i,true,i %% 5 <> 0
            FROM generate_series(1,5000) i""", (PID,))
        c.execute("""INSERT INTO public.jobs(id,project_id,assigned_driver_user_id,assigned_vehicle_id,status,created_at)
            SELECT md5('history-'||i||'-'||h)::uuid,%s,md5('driver-'||i)::uuid,'vehicle-'||i,'settled',now()-interval '1 day'
            FROM generate_series(1,5000) i CROSS JOIN generate_series(1,10) h""", (PID,))
        c.execute("""INSERT INTO public.jobs(id,project_id,assigned_driver_user_id,assigned_vehicle_id,status,created_at)
            SELECT md5('active-'||i)::uuid,%s,md5('driver-'||i)::uuid,'vehicle-'||i,'in_progress',now()
            FROM generate_series(1,5000) i WHERE i %% 5=0""", (PID,))
        c.execute("""INSERT INTO public.marketplace_driver_locations
            SELECT %s,md5('driver-'||i)::uuid,'vehicle-'||i,23.1,-82.4,10,0,0,now()-interval '1 minute',now(),now()
            FROM generate_series(1,5000) i""", (PID,))
        c.execute("ANALYZE")


def worker(ids):
    access_ms, gps_ms = [], []
    with connect() as c:
        for i in ids:
            actor = md5(f"driver-{i}".encode()).hexdigest()
            vehicle = f"vehicle-{i}"
            c.execute("select set_config('request.jwt.claim.sub', %s, false)", (actor,))
            start = perf_counter()
            access = c.execute("select public.get_my_tuktuk_conductor_app_access()").fetchone()[0]
            access_ms.append((perf_counter() - start) * 1000)
            if access != {"suspended": False, "reason": None}:
                raise AssertionError("unexpected access decision")
            start = perf_counter()
            gps = c.execute("""select public.update_my_marketplace_driver_location(
                %s,23.1,-82.4,10,0,0,clock_timestamp())""", (vehicle,)).fetchone()[0]
            gps_ms.append((perf_counter() - start) * 1000)
            if gps["vehicle_id"] != vehicle or gps["driver_user_id"].replace("-", "") != actor:
                raise AssertionError("GPS response identity mismatch")
    return access_ms, gps_ms


def percentile(values, q):
    return sorted(values)[math.ceil(len(values) * q) - 1]


def run(version, size):
    began = perf_counter()
    with ThreadPoolExecutor(max_workers=WORKERS) as pool:
        batches = list(pool.map(worker, (range(i, size+1, WORKERS) for i in range(1, WORKERS+1))))
    elapsed = perf_counter() - began
    access = [v for a, _ in batches for v in a]
    gps = [v for _, g in batches for v in g]
    assert len(access) == len(gps) == size
    report = {
        "scope": "ISOLATED_POSTGRESQL_SCHEMA_SUBSET",
        "version": version, "logical_drivers": size,
        "max_parallel_database_connections": WORKERS,
        "successful_rpc_calls": len(access)+len(gps),
        "errors": 0, "elapsed_seconds": round(elapsed, 3),
        "rpc_calls_per_second_including_setup": round((len(access)+len(gps))/elapsed, 2),
        "access_p50_ms": round(median(access), 3),
        "access_p95_ms": round(percentile(access, .95), 3),
        "gps_p50_ms": round(median(gps), 3),
        "gps_p95_ms": round(percentile(gps, .95), 3),
        "gps_p99_ms": round(percentile(gps, .99), 3),
    }
    print(json.dumps(report), flush=True)
    return report


def main():
    definitions = {
        "before": rpc_definition("20261118211000_last_accepted_driver_gps_strict_latest.sql"),
        "after": rpc_definition("20261129130136_gps_rpc_skip_redundant_reads.sql"),
    }
    seed()
    results = []
    for index, size in enumerate(TIERS):
        versions = ("before", "after") if index % 2 == 0 else ("after", "before")
        for version in versions:
            with connect() as c:
                c.execute(definitions[version])
            worker(range(1, 17))  # warm-up; not counted
            results.append(run(version, size))
    Path("gps-scale-results.json").write_text(json.dumps(results, indent=2)+"\n")


if __name__ == "__main__":
    main()
