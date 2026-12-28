"""Tests for the free tier guard, against a fake Azure. Changes nothing real."""
import sys
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parent.parent / "scripts"))
import free_tier_guard as guard  # noqa: E402

NOW = datetime(2030, 1, 10, tzinfo=timezone.utc)


class FakeAzure:
    def __init__(self, replica_minutes, status="Running", tag=None, metric=True, fail_stop=()):
        self.minutes, self.status, self.tag = replica_minutes, status, tag
        self.metric, self.fail_stop, self.changes = metric, fail_stop, []

    def rest(self, method, path, body=None):
        name = path.split("containerApps/")[1].split("/")[0].split("?")[0]
        if method != "get":
            action = body["operation"] if body else path.split("?")[0].rsplit("/", 1)[1]
            if action == "stop" and name in self.fail_stop:
                raise RuntimeError("refused")
            self.changes.append((name, action))
            return {}
        if "/metrics?" in path:
            if not self.metric:
                return {"value": []}
            # All the usage falls in the first week.
            first = "timespan=2030-01-01" in path
            points = [{"maximum": 1}] * self.minutes if "Replicas" in path and first else []
            return {"value": [{"timeseries": [{"data": points}]}]}
        return {
            "id": path.split("?")[0],
            "tags": {guard.TAG: self.tag} if self.tag else None,
            "properties": {
                "runningStatus": self.status,
                "provisioningState": "Succeeded",
                "template": {"containers": [{"resources": {"cpu": 0.25, "memory": "0.5Gi"}}]},
            },
        }


def run(azure, dry_run=False, names=("web", "api")):
    with mock.patch.object(guard, "rest", azure.rest), mock.patch("builtins.print"):
        guard.run("sub", "group", names, 0.80, dry_run, NOW)
    return azure.changes


class GuardTest(unittest.TestCase):
    # Two apps x 0.25 vCPU: 80% of 180,000 vCPU-seconds is 4,800 minutes each.
    def test_below_the_threshold_changes_nothing(self):
        self.assertEqual(run(FakeAzure(4799)), [])

    def test_at_the_threshold_tags_then_stops_every_app(self):
        self.assertEqual(run(FakeAzure(4800)), [("web", "Merge"), ("web", "stop"), ("api", "Merge"), ("api", "stop")])

    def test_dry_run_changes_nothing(self):
        self.assertEqual(run(FakeAzure(9000), dry_run=True), [])

    def test_starts_again_in_a_later_month(self):
        self.assertEqual(run(FakeAzure(0, "Stopped", "2029-12"), names=["web"]), [("web", "start"), ("web", "Delete")])

    def test_stays_stopped_in_the_same_month(self):
        self.assertEqual(run(FakeAzure(0, "Stopped", "2030-01")), [])

    def test_leaves_an_app_stopped_by_hand(self):
        self.assertEqual(run(FakeAzure(0, "Stopped")), [])

    def test_a_missing_metric_is_an_error(self):
        with self.assertRaises(RuntimeError):
            run(FakeAzure(0, metric=False))

    def test_one_failure_does_not_protect_the_other_app(self):
        azure = FakeAzure(4800, fail_stop=("web",))
        with self.assertRaises(SystemExit):
            run(azure)
        self.assertIn(("api", "stop"), azure.changes)


if __name__ == "__main__":
    unittest.main()
