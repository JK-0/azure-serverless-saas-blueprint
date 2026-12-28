#!/usr/bin/env python3
"""Stop the container apps before the monthly free allowance runs out.

Measures usage since the start of the month (UTC) as running-replica minutes x
allocated CPU and memory, from the live `Replicas` metric. Billing data can't be
used: free usage never appears in it, so it reads 0 until charges begin.

At the threshold of any allowance, every app is stopped and tagged with the
month. In a later month, only tagged apps are started, so an app someone stopped
by hand stays stopped. Scheduled jobs are not counted.

The allowance belongs to the subscription. Pass every app that shares it.
Any failed or missing measurement ends with an error, so the workflow goes red.
Needs the Azure CLI, signed in.
"""
import argparse
import json
import subprocess
import time
from datetime import datetime, timedelta, timezone

ARM = "https://management.azure.com"
API = "api-version=2024-03-01"
FREE = {"vcpu_seconds": 180_000, "gib_seconds": 360_000, "requests": 2_000_000}
TAG = "free-tier-guard-stopped"


def rest(method, path, body=None):
    cmd = ["az", "rest", "--method", method, "--url", ARM + path, "-o", "json"]
    if body is not None:
        cmd += ["--body", json.dumps(body)]
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
    if result.returncode:
        raise RuntimeError(f"{method} {path.split('?')[0]} failed: {result.stderr.strip()[-500:]}")
    return json.loads(result.stdout) if result.stdout.strip() else {}


def metric_sum(app_id, name, aggregation, start, end):
    """Sum per-minute values, a week at a time to keep responses small."""
    total, current = 0.0, start
    while current < end:
        stop = min(current + timedelta(days=7), end)
        span = f"{current:%Y-%m-%dT%H:%M:%SZ}/{stop:%Y-%m-%dT%H:%M:%SZ}"
        data = rest("get", f"{app_id}/providers/Microsoft.Insights/metrics?api-version=2024-02-01"
                           f"&metricnames={name}&aggregation={aggregation}&interval=PT1M&timespan={span}")
        if not data.get("value"):
            raise RuntimeError(f"no {name} metric returned for {app_id}")
        for series in data["value"][0]["timeseries"]:
            total += sum(point.get(aggregation.lower()) or 0 for point in series["data"])
        current = stop
    return total


def decide(usage, stopped_tag, running, month, threshold):
    """Return 'stop', 'start' or 'none' for one app."""
    if any(usage[key] >= FREE[key] * threshold for key in FREE):
        return "stop" if running else "none"
    if stopped_tag and stopped_tag != month and not running:
        return "start"
    return "none"


def set_tag(app_id, month, operation):
    rest("patch", f"{app_id}/providers/Microsoft.Resources/tags/default?api-version=2021-04-01",
         {"operation": operation, "properties": {"tags": {TAG: month}}})


def wait_settled(app_id):
    """Azure rejects changes while a stop or start is still in progress."""
    for _ in range(30):
        if rest("get", f"{app_id}?{API}")["properties"]["provisioningState"] != "InProgress":
            return
        time.sleep(5)
    raise RuntimeError("still in progress after waiting")


def run(subscription, resource_group, names, threshold, dry_run, now=None):
    now = now or datetime.now(timezone.utc)
    start = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    month = f"{now:%Y-%m}"
    base = f"/subscriptions/{subscription}/resourceGroups/{resource_group}/providers/Microsoft.App/containerApps"

    usage, apps = dict.fromkeys(FREE, 0.0), []
    for name in names:
        app = rest("get", f"{base}/{name}?{API}")
        size = app["properties"]["template"]["containers"][0]["resources"]
        seconds = 60 * metric_sum(app["id"], "Replicas", "Maximum", start, now)
        usage["vcpu_seconds"] += seconds * float(size["cpu"])
        usage["gib_seconds"] += seconds * float(size["memory"].removesuffix("Gi"))
        usage["requests"] += metric_sum(app["id"], "Requests", "Total", start, now)
        apps.append((name, app))
        print(f"{name}: ran {seconds / 3600:.1f} h this month, status {app['properties'].get('runningStatus')}")
    for key, limit in FREE.items():
        print(f"{key}: {usage[key]:,.0f} of {limit:,} ({usage[key] / limit:.1%})")

    failures = []
    for name, app in apps:
        running = app["properties"].get("runningStatus") != "Stopped"
        tag = (app.get("tags") or {}).get(TAG)
        action = decide(usage, tag, running, month, threshold)
        print(f"{name}: action={action}{' (dry run)' if dry_run else ''}")
        if action == "none" or dry_run:
            continue
        try:
            if action == "stop":
                # Tag first: a stopped app without the tag would never restart.
                set_tag(app["id"], month, "Merge")
                rest("post", f"{app['id']}/stop?{API}")
                print(f"::warning title=Free tier guard::{name} stopped until next month")
            else:
                rest("post", f"{app['id']}/start?{API}")
                wait_settled(app["id"])
                set_tag(app["id"], tag, "Delete")
                print(f"::notice title=Free tier guard::{name} started")
        except Exception as error:  # Still try the other apps.
            failures.append(f"{name}: {error}")
    if failures:
        raise SystemExit("\n".join(failures))


def main():
    parser = argparse.ArgumentParser(description="Stop container apps before the free allowance runs out.")
    parser.add_argument("--subscription", required=True)
    parser.add_argument("--resource-group", required=True)
    parser.add_argument("--apps", required=True, nargs="+")
    parser.add_argument("--threshold", type=float, default=0.80)
    parser.add_argument("--dry-run", action="store_true", help="report usage and change nothing")
    args = parser.parse_args()
    if not 0 < args.threshold <= 1:
        parser.error("--threshold must be above 0 and at most 1")
    run(args.subscription, args.resource_group, args.apps, args.threshold, args.dry_run)


if __name__ == "__main__":
    main()
