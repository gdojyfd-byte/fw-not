from copy import deepcopy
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
        event = dict(repository=self.event["repository"], inputs=dict(pr="7"),
                     ref="refs/heads/main", sender=dict(login="gdojyfd-byte"))
        self.assertEqual(c.validate(event, self.pull, 7, "b"*40), "a"*40)
        for changes in (dict(inputs=dict(pr="8")), dict(ref="refs/heads/x"), dict(sender=dict(login="x"))):
            with self.assertRaises(ValueError):
                c.validate(dict(event, **changes), self.pull, 7, "b"*40)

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
