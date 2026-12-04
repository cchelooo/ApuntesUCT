import json
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
from datetime import date
from pathlib import Path
from unittest.mock import patch

import project_burndown as burndown


class SprintWindowsTest(unittest.TestCase):
    def test_s3_has_four_weeks_from_each_teams_s2_close(self):
        for team, start, end, weekday in (
            ("INT2", "2026-11-04", "2026-12-02", 2),
            ("INT4", "2026-11-05", "2026-12-03", 3),
        ):
            for scope in ("Equipo", "Integrante"):
                rows = [{
                    "snapshot_date": "2026-11-06",
                    "sprint": "S3",
                    "scope": scope,
                    "key": team if scope == "Equipo" else "member",
                    "equipo": team,
                }]
                first, last = burndown.chart_window(rows, None, None)
                self.assertEqual(first, date.fromisoformat(start))
                self.assertEqual(last, date.fromisoformat(end))
                self.assertEqual(first, burndown.configured_team_window(team, "S2")[1])
                self.assertEqual((last - first).days, 28)
                self.assertEqual(first.weekday(), weekday)
                self.assertEqual(last.weekday(), weekday)

    def test_s3_is_accepted_by_each_daily_command(self):
        parser = burndown.build_parser()
        for command in ("capture", "render", "all"):
            self.assertEqual(parser.parse_args([command]).sprint, "S3")
            self.assertEqual(parser.parse_args([command, "--sprint", "S3"]).sprint, "S3")

    def test_s3_observation_after_the_deadline_does_not_extend_the_ideal_line(self):
        with tempfile.TemporaryDirectory() as tmp:
            report = Path(tmp)
            snapshots = report / "snapshots.csv"
            burndown.write_snapshot_rows(snapshots, [
                burndown.snapshot_row(
                    "2026-12-03", "S3", "Equipo", "INT2", "INT2", "INT2",
                    burndown.Hours(assigned=120, used=85, remaining=35),
                )
            ])
            burndown.render_all(snapshots, report, "S3", None, None)
            chart = ET.parse(report / "charts" / "team-int2.svg")

            def line_x(color):
                line = chart.find(f".//{{*}}polyline[@stroke='{color}']")
                return [float(point.split(",")[0]) for point in line.attrib["points"].split()]

            start, observed_end = line_x("#2563eb")
            _, ideal_end = line_x("#f97316")
            self.assertAlmostEqual(ideal_end, start + (observed_end - start) * 28 / 29, places=2)
            labels = {node.text: node for node in chart.findall(".//{*}text")}
            self.assertEqual(labels["12/02"].attrib["text-anchor"], "end")
            self.assertEqual(labels["12/03"].attrib["text-anchor"], "middle")

    def test_s2_has_five_weeks_and_each_teams_own_dates(self):
        for team, start, end in (
            ("INT2", "2026-09-30", "2026-11-04"),
            ("INT4", "2026-10-01", "2026-11-05"),
        ):
            rows = [{
                "snapshot_date": "2026-10-03",
                "sprint": "S2",
                "scope": "Equipo",
                "key": team,
            }]
            first, last = burndown.chart_window(rows, None, None)
            self.assertEqual(first, date.fromisoformat(start))
            self.assertEqual(last, date.fromisoformat(end))
            self.assertEqual((last - first).days, 35)

    def test_historical_s1_members_keep_the_original_window(self):
        for team, start, end in (
            ("INT2", "2026-09-02", "2026-09-30"),
            ("INT4", "2026-09-03", "2026-10-01"),
        ):
            rows = [{
                "snapshot_date": "2026-09-30",
                "sprint": "S1",
                "scope": "Integrante",
                "key": "member",
                "equipo": team,
            }]
            self.assertEqual(
                burndown.chart_window(rows, None, None),
                (date.fromisoformat(start), date.fromisoformat(end)),
            )

    def test_incomplete_project_capture_is_rejected(self):
        payload = {"totalCount": 204, "items": [{}] * 200}
        result = subprocess.CompletedProcess([], 0, stdout=json.dumps(payload))
        with patch.object(burndown.subprocess, "run", return_value=result):
            with self.assertRaisesRegex(SystemExit, "incompleta"):
                burndown.fetch_project("cchelooo", 2, 200)


if __name__ == "__main__":
    unittest.main()
