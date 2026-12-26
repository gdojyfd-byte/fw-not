from contextlib import redirect_stdout
from copy import deepcopy
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from PIL import Image

import capture as c


class Visuals(unittest.TestCase):
    def setUp(self):
        repo = dict(full_name=c.REPO, id=c.ID, default_branch="main")
        self.pull = dict(number=7, state="open", base=dict(repo=repo, ref="main", sha="b"*40),
                         head=dict(repo=repo, ref="feature/pen", sha="a"*40))
        self.event = dict(repository=repo, action="requested", workflow_run=dict(
            path=".github/workflows/tests.yml", event="pull_request", repository=repo, head_repository=repo,
            pull_requests=[deepcopy(self.pull)], head_sha="a"*40, head_branch="feature/pen"))
        self.manual = dict(repository=repo, inputs=dict(pr="7"), ref="refs/heads/main",
                           sender=dict(login="gdojyfd-byte"))

    def manual_env(self, root):
        (root/"event").write_text(json.dumps(self.manual))
        return dict(PR="7", GITHUB_REF="refs/heads/main", GITHUB_SHA="c"*40,
                    GITHUB_EVENT_NAME="workflow_dispatch", GITHUB_EVENT_PATH=str(root/"event"),
                    GITHUB_STEP_SUMMARY=str(root/"summary"), GITHUB_OUTPUT=str(root/"output"),
                    RUNNER_TEMP=str(root), FLUTTER_ROOT=str(root))

    def test_old_base_and_independent_event_snapshot(self):
        self.event["workflow_run"]["pull_requests"][0]["base"]["sha"] = "d"*40
        for event in (self.manual, self.event):
            self.assertEqual(c.validate(event, self.pull, 7, "c"*40), "a"*40)
            with self.assertRaises(ValueError):
                c.validate(event, dict(self.pull, state="closed"), 7, "c"*40)

    def test_event_still_binds_both_repositories_refs_and_head_sha(self):
        for side, field, value in (("base", "ref", "other"), ("head", "ref", "other"),
                                   ("head", "sha", "d"*40), ("head", "repo", dict(id=0)),
                                   ("base", "repo", dict(id=0))):
            event = deepcopy(self.event)
            event["workflow_run"]["pull_requests"][0][side][field] = value
            with self.subTest(side=side, field=field), self.assertRaises(ValueError):
                c.validate(event, self.pull, 7, "c"*40)

    def test_only_current_pull(self):
        self.assertEqual(c.validate(self.event, self.pull, 7, "b"*40), "a"*40)
        for side, field, value in (("base", "ref", "other"), ("head", "sha", "c"*40),
                                   ("head", "repo", dict(full_name="x/fork", id=10)),
                                   ("base", "repo", dict(full_name=c.REPO, id=10))):
            pull = deepcopy(self.pull)
            pull[side][field] = value
            with self.assertRaises(ValueError):
                c.validate(self.event, pull, 7, "b"*40)
        for field, value in (("event", "push"), ("path", "bad"), ("pull_requests", []),
                             ("head_repository", dict(full_name="x/fork", id=c.ID))):
            event = deepcopy(self.event)
            event["workflow_run"][field] = value
            with self.assertRaises(ValueError):
                c.validate(event, self.pull, 7, "b"*40)

    def test_manual(self):
        event = self.manual
        self.assertEqual(c.validate(event, self.pull, 7, "b"*40), "a"*40)
        for changes in (dict(inputs=dict(pr="8")), dict(ref="refs/heads/x"), dict(sender=dict(login="x"))):
            with self.assertRaises(ValueError):
                c.validate(dict(event, **changes), self.pull, 7, "b"*40)

    def test_recheck_before_publication(self):
        def package(before, after, scenes, work):
            (work/"images").mkdir()
            (work/"record").mkdir()

        for field, value, publish in (("base", {"sha": "e"*40}, True),
                                      ("head", {"sha": "f"*40}, False),
                                      ("base", {"ref": "untrusted-target"}, False)):
            latest = deepcopy(self.pull)
            latest[field].update(value)
            responses = [io.BytesIO(json.dumps(pr).encode()) for pr in (self.pull, latest)]
            with self.subTest(change=value), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                env = self.manual_env(root)
                tips = iter((self.pull["head"]["sha"], latest["head"]["sha"]))
                bases = iter(("1"*40, "2"*40))

                def git(*args):
                    if args == ("rev-parse", "HEAD"):
                        return env["GITHUB_SHA"]
                    if args == ("rev-parse", "FETCH_HEAD"):
                        return next(tips)
                    if args[0] == "merge-base":
                        return next(bases)
                    if args[0] == "diff":
                        return "lib/pen.dart"
                    return "sdk"

                with (patch.dict(os.environ, env), patch.object(c, "urlopen", side_effect=responses),
                      patch.object(c.subprocess, "run"), patch.object(c, "git", side_effect=git),
                      patch.object(c, "build"), patch.object(c, "render"),
                      patch.object(c, "package", side_effect=package), redirect_stdout(io.StringIO())):
                    if publish:
                        c.main()
                        self.assertIn("video=yes", (root/"output").read_text())
                    else:
                        with self.assertRaises(SystemExit):
                            c.main()
                        self.assertFalse((root/"output").exists())
                        summary = (root/"summary").read_text()
                        self.assertIn("PR ucu" if field == "head" else "main", summary)
                        self.assertNotIn("untrusted-target", summary)
                self.assertEqual((root/"images").exists(), publish)
                self.assertEqual((root/"record").exists(), publish)

    def test_fetched_tip_must_match_api_even_on_manual_run(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            env = self.manual_env(root)
            response = io.BytesIO(json.dumps(self.pull).encode())
            with (patch.dict(os.environ, env), patch.object(c, "urlopen", return_value=response),
                  patch.object(c.subprocess, "run"), patch.object(c, "git", side_effect=["c"*40, "f"*40]),
                  redirect_stdout(io.StringIO()), self.assertRaises(SystemExit)):
                c.main()
            self.assertEqual((root/"summary").read_text().strip(), c.STALE_HEAD)

    def test_early_rejection_summary_never_echoes_raw_errors(self):
        with tempfile.TemporaryDirectory() as tmp:
            summary = Path(tmp)/"summary"
            log = io.StringIO()
            with (patch.dict(os.environ, GITHUB_STEP_SUMMARY=str(summary)),
                  patch.object(c, "resolve", side_effect=ValueError("untrusted\n::error::payload")),
                  redirect_stdout(log), self.assertRaises(SystemExit)):
                c.main()
            self.assertIn("doğrulanamadı", summary.read_text())
            self.assertNotIn("untrusted", summary.read_text() + log.getvalue())

    def test_selection(self):
        self.assertEqual(c.scenarios(["docs/pen.md", "lib/unrelated.dart", "test/selection_test.dart"]), [])
        self.assertEqual(c.scenarios(["lib/pen_modal.dart", "lib/tools/pen.dart"]), ["menu", "write"])
        self.assertEqual(c.scenarios(["lib/dock.dart", "lib/selection_frame.dart", "lib/eraser.dart"]),
                         ["toolbar", "move"])
        stacked = ["lib/pen_modal.dart", "lib/planet_lasso.dart", "lib/selection_frame.dart", "lib/pen.dart"]
        self.assertEqual(c.scenarios(stacked), ["select", "move"])
        self.assertEqual(c.scenarios(stacked + ["test/fluid_writing_test.dart"]), ["write", "menu"])
        self.assertEqual(c.scenarios(["test/fluid_writing_test.dart"]), [])
        for scene, filename in zip(("write","shape","select","move","erase","toolbar","menu","reopen"),
                                   ("fluid","shape","lasso","selection_layout","eraser","toolbar/dock","pen_modal","save")):
            self.assertIn(scene, c.scenarios(["lib/"+filename+".dart"]))

    def test_isolated_runtime(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(c, "docker") as docker:
            root = Path(tmp)
            c.render(root/"bundle", root/"out", ["write"], root/"engine")
            args, timeout = docker.call_args.args
            self.assertIn("--network=none", args)
            self.assertIn("--read-only", args)
            self.assertNotIn("GITHUB", str(args))
            self.assertLessEqual(timeout, 330)

    def test_visible_difference_only(self):
        a = Image.new("RGB", (4, 1), "white")
        b = Image.new("RGB", (4, 1), "#fdfdfd")
        self.assertEqual(c.difference(a, b), 0)
        self.assertEqual(c.difference(a, Image.new("RGB", a.size)), 4)
        with tempfile.TemporaryDirectory() as tmp, patch.object(c, "compare", return_value={}):
            root = Path(tmp)
            self.assertEqual(c.package(root, root, ["write"], root), c.NO_CHANGE)
            self.assertEqual(list(root.iterdir()), [])
