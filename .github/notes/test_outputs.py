"""Exercise real Git indexes with synthetic files, without a remote or any model calls."""

import base64
import json
import os
import runpy
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

from generate import SCREENS, SCREEN_TEST, UnexpectedImage, mismatches
from protocol import Task, progress
from safety import SecretFound, scan
from work import BlockedFile, Work, git

runner = runpy.run_path(".github/notes/__main__.py")
execute = runner["execute"]
Stopped = runner["Stopped"]
TEST = "test/labels_test.dart"
IMAGE = "metadata/en-US/images/phoneScreenshots/2_editor.png"
BEFORE = b"\x89PNG\r\n\x1a\nbefore"
AFTER = b"\x89PNG\r\n\x1a\nafter"
TOKEN = "fixture-app-value-123456"


def generated(outputs):
    return subprocess.CompletedProcess([], 0, json.dumps({
        path: base64.b64encode(data).decode() for path, data in outputs.items()
    }))


class Outputs(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        original = Path.cwd()
        self.addCleanup(os.chdir, original)
        os.chdir(root)
        git("init", "-q")
        for path in (TEST, SCREEN_TEST, IMAGE, "lib/a.dart", "lib/i18n/strings_tr.g.dart", "AGENTS.md"):
            Path(path).parent.mkdir(parents=True, exist_ok=True)
            Path(path).write_bytes(BEFORE if path == IMAGE else b"original")
        git("add", ".")
        git("-c", "user.name=Fixture", "-c", "user.email=test@example.org", "commit", "-qm", "base")
        task = Task(5, "claude/issue-5-20261005-110000", {}, "görünüş", "orta", "Renk", "uygula")
        with patch("work.ROOT", root), patch.object(Work, "remote", return_value=""):
            self.work = Work(task, root, TOKEN)
        self.work.remote = Mock(return_value=self.work.head)
        self.work.test = Mock(return_value=(True, "ok"))
        self.work.push = Mock()
        self.messages = []

    def run_work(self, agent):
        self.work.agent = agent
        execute(self.work, TOKEN, self.messages.append)

    def test_slang_and_manual_output(self):
        output = "lib/i18n/strings_tr.g.dart"
        (self.work.src / output).write_text("manual")
        with self.assertRaises(BlockedFile):
            self.work.stage(TEST)
        self.assertEqual((self.work.src / output).read_text(), "original")
        files = {}
        for lang, text in (("tr", "Oku"), ("en", "Read")):
            (self.work.src / f"lib/i18n/{lang}.i18n.yaml").write_text("label: " + text)
            files[f"lib/i18n/strings_{lang}.g.dart"] = ("/// Generated file. Do not edit.\n" + text).encode()
        self.work.container = Mock(return_value=generated(files))
        self.run_work(Mock(side_effect=[TEST, "UYGUN: iki dil", "İstenen 1 ✓"]))
        self.work.container.assert_called_once_with("generate", "slang")
        for path, value in files.items():
            self.assertEqual((self.work.snapshot / path).read_bytes(), value)
            self.assertIn(path, self.work.check())

    def test_retry_after_blocked_edit(self):
        bad = self.work.src / "AGENTS.md"
        bad.write_text("change")
        (self.work.src / "lib/a.dart").write_text("allowed")
        agent = Mock(side_effect=[TEST, TEST, "UYGUN: kontrol", "İstenen 1 ✓"])
        self.run_work(agent)
        self.assertIn("AGENTS.md", agent.call_args_list[1].args[1])
        self.assertEqual(bad.read_text(), "original")
        self.work.push.assert_called_once()

    def test_exhaustion_and_platform_explanations(self):
        def repeat(role, feedback):
            (self.work.src / "pubspec.yaml").write_text("change")
            return TEST

        agent = Mock(side_effect=repeat)
        with self.assertRaises(Stopped) as error:
            self.run_work(agent)
        self.assertEqual(agent.call_count, 4)
        self.assertIn("izin verilen", str(error.exception))
        for kind in ("ANDROID", "WINDOWS", "PAKET"):
            with self.assertRaises(Stopped) as error:
                self.run_work(Mock(return_value="SINIR: " + kind))
            body = progress("uygulayici", stuck=True, reason=str(error.exception))
            self.assertIn("takıldı | ", body)
            self.assertNotIn("pubspec", body)
        self.work.push.assert_not_called()

    def test_raw_and_encoded_credentials(self):
        env = {"CLAUDE_CODE_OAUTH_TOKEN": "fixture-oauth-123456", "GH_TOKEN": "fixture-gh-123456"}
        with patch.dict(os.environ, env):
            for secret in [*env.values(), TOKEN, "ghp_" + "a"*36, "sk-ant-oat01-" + "b"*48]:
                for value in [secret, base64.b64encode(secret.encode()).decode()]:
                    with self.assertRaises(SecretFound) as error:
                        scan("commit " + value, TOKEN)
                    self.assertNotIn(value, str(error.exception))
                    for path in ["lib/a.dart", TEST]:
                        file = self.work.src / path
                        file.write_text("x"*90000 + "\n" + value)
                        with self.assertRaises(SecretFound):
                            self.work.stage(TEST)
                        file.write_text("original")
                    (self.work.src / "lib/a.dart").write_text("ok")
                    with self.assertRaises(SecretFound):
                        self.run_work(Mock(side_effect=[TEST, "UYGUN: ok", "İstenen 1 ✓ " + value]))
                    self.assertNotIn(value, "\n".join(self.messages))

    def test_recheck_index_at_push(self):
        path = self.work.src / "lib/a.dart"
        path.write_text("allowed")
        self.work.stage(TEST)
        path.write_bytes(b"\0" + TOKEN.encode())
        self.work.index("add", "--", "lib/a.dart")
        with self.assertRaises(SecretFound):
            Work.push(self.work, TOKEN)

    def test_only_selected_pixel_mismatches(self):
        rows = [{"type": "testStart", "test": {"id": 1, "name": SCREENS[IMAGE]}},
                {"type": "print", "testID": 1, "message": f'Golden "../{IMAGE}": Pixel test failed: 3%'},
                {"type": "testDone", "testID": 1, "result": "error"}]
        self.assertEqual(mismatches(rows, set(SCREENS)), {IMAGE})
        with self.assertRaises(UnexpectedImage):
            mismatches(rows, set())
        with self.assertRaises(ValueError):
            mismatches(rows + [dict(rows[-1], testID=2)], {IMAGE})

    def test_images_required_and_reported(self):
        (self.work.src / "lib/a.dart").write_text("changed")
        self.work.container = Mock(return_value=generated({IMAGE: AFTER}))
        choice = "GÖRSEL " + IMAGE
        with self.assertRaises(UnexpectedImage):
            self.run_work(Mock(side_effect=[choice, "UYGUN: ok"]))
        self.work.push.assert_not_called()
        data = json.loads(self.work.review_input("compare"))
        images = [base64.b64decode(c["source"]["data"]) for c in data["message"]["content"] if c["type"] == "image"]
        self.assertEqual(images, [BEFORE, AFTER])
        agent = Mock(side_effect=[choice, "UYGUN: ok\nGÖRDÜM " + IMAGE + " | Renk değişti", "İstenen 1 ✓"])
        self.run_work(agent)
        self.assertIn(IMAGE, agent.call_args_list[1].args[1])
        self.assertIn(IMAGE, self.messages[-1])
        self.work.push.assert_called_once()

    def test_unexpected_image_blocks_checkpoint(self):
        (self.work.src / "lib/a.dart").write_text("changed")
        extra = IMAGE.replace("2_editor", "1_home")
        self.work.container = Mock(return_value=generated({extra: AFTER}))
        with self.assertRaises(UnexpectedImage):
            self.run_work(Mock(return_value="GÖRSEL " + IMAGE))
        self.work.push.assert_not_called()
