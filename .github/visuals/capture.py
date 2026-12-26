"""Trusted main-only driver. No build directory or program output becomes an artifact."""
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import tempfile
from urllib.request import urlopen

from PIL import Image, ImageChops

REPO = "gdojyfd-byte/fw-not"
ID = 1511178973
IMAGE = "ghcr.io/saber-notes/saber_test_env@sha256:6c1e87325ad9f057dc7513f945cbeea0ead6d48d0db852062bd0f39662568ec5"
VIEWS = [(width, theme) for width in (800, 1440) for theme in ("light", "dark")]
LABELS = {"write": "Yazma", "shape": "Şekil", "select": "Kementle seçme", "move": "Taşıma",
          "erase": "Silme", "toolbar": "Araç çubuğu", "menu": "Kalem menüsü", "reopen": "Kaydet ve yeniden aç"}
NO_CHANGE = "Kayıt bu değişikliği gösteremedi"
UNRELATED = "Kayıt atlandı. Değişen dosyalar için uygun senaryo yok."
FAILED = "Görüntü alınamadı. Çekim tamamlanamadı."
RULES = [
    ("menu", r"pen_modal|ink_preview|pen_menu|pen_feel|line_choices"),
    ("toolbar", r"dock|color_bar|color_option|toolbar_button|fw_panel|size_picker"),
    ("write", r"fluid|latency|live_ink|predict|smoothing|pressure|pen_cursor"),
    ("select", r"lasso|planet|selection_bar|/select\.dart"),
    ("move", r"selection_frame|selection_layout|move|transform|selection_handle"),
    ("shape", r"shape|hold_line|line_style|rectangle|circle|geometry"),
    ("erase", r"eraser|erase"),
    ("reopen", r"file_manager|serializ|save|/sbn/|editor_core_info"),
    ("toolbar", r"/toolbar/"),
    ("write", r"/canvas/|/pen\.dart|/pages/editor/editor\.dart|/theming/"),
]


def scenarios(paths):
    files = [p for p in paths if p.startswith(("lib/", "packages/")) and p.endswith(".dart")]
    found = []
    for name, pattern in RULES:
        if name not in found and any(re.search(pattern, p) for p in files):
            found.append(name)
    # Stacked PRs can contain several complete tools. A dedicated control or
    # regression test can prioritize a scene, never enable one by itself.
    priority = []
    for suffix, names in (
        ("/line_choices.dart", ("menu", "write")),
        ("/fluid_writing_test.dart", ("write", "menu")),
        ("/selection_frame.dart", ("select", "move")),
        ("/dock_layout.dart", ("toolbar",)),
        ("/planet_lasso.dart", ("select",)),
    ):
        if all(name in found for name in names) and any(path.endswith(suffix) for path in paths):
            priority.extend(names)
    return list(dict.fromkeys(priority + found))[:2]


def require(ok):
    if not ok:
        raise ValueError("Capture validation failed")


def validate(event, pull, number, main):
    def same(repo):
        return repo["id"] == ID and repo["full_name"] == REPO

    require(same(event["repository"]) and event["repository"]["default_branch"] == "main")
    require(pull["number"] == number and pull["state"] == "open")
    base, head = pull["base"], pull["head"]
    require(same(base["repo"]) and same(head["repo"]) and base["ref"] == "main" and base["sha"] == main)
    require(head["ref"] != "main" and re.fullmatch("[0-9a-f]{40}", head["sha"]))
    if "workflow_run" in event:
        run = event["workflow_run"]
        link, = run["pull_requests"]
        require(event["action"] == "requested" and run["event"] == "pull_request"
                and run["path"] == ".github/workflows/tests.yml" and same(run["head_repository"])
                and same(run["repository"]) and link["number"] == number
                and run["head_sha"] == head["sha"] and run["head_branch"] == head["ref"])
        for key in ("head", "base"):
            require(link[key]["repo"]["id"] == ID and link[key]["sha"] == pull[key]["sha"]
                    and link[key]["ref"] == pull[key]["ref"])
    else:
        require(event["ref"] == "refs/heads/main" and event["inputs"]["pr"] == str(number)
                and event["sender"]["login"] == "gdojyfd-byte")
    return head["sha"]


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def resolve():
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
    number = int(os.environ["PR"])
    require(number > 0 and os.environ["GITHUB_REF"] == "refs/heads/main")
    require(os.environ["GITHUB_EVENT_NAME"] == ("workflow_run" if "workflow_run" in event else "workflow_dispatch"))
    main = git("rev-parse", "HEAD")
    require(main == os.environ["GITHUB_SHA"])
    with urlopen(f"https://api.github.com/repos/{REPO}/pulls/{number}", timeout=15) as response:
        head = validate(event, json.load(response), number, main)
    subprocess.run(["git", "fetch", "--no-tags", "origin", f"refs/pull/{number}/head"], check=True)
    require(git("rev-parse", "FETCH_HEAD") == head)
    base = git("merge-base", main, head)
    return base, head


def docker(args, timeout, stdin=None):
    # Untrusted stdout must never be interpreted as Actions commands.
    subprocess.run(["docker", "run", "--rm", "--security-opt=no-new-privileges", "--pids-limit=512",
                    "--memory=6g", *args], stdin=stdin, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                   timeout=timeout, check=True)


def build(commit, bundle, sdk):
    bundle.mkdir()
    with tempfile.TemporaryFile() as source:
        subprocess.run(["git", "archive", commit], stdout=source, check=True)
        source.seek(0)
        docker(["-i", "-e", "CI=true", "-e", f"OUTPUT_OWNER={os.getuid()}:{os.getgid()}", "-v", f"{sdk}:/sdk:ro", "-v", f"{bundle}:/bundle",
                "-v", f"{Path(__file__).with_name('replay.dart').resolve()}:/app/replay.dart:ro",
                "-w", "/app", IMAGE, "bash", "-ec", """
            cp -a /sdk /root/flutter
            git config --global --add safe.directory /root/flutter
            tar -xf -
            flutter pub get
            flutter build bundle --no-pub --debug --target-platform=linux-x64 -t replay.dart
            cp -r build/flutter_assets/. /bundle
            chown -Rh "$OUTPUT_OWNER" /bundle
        """], 630, source)


def render(bundle, output, scenes, engine):
    output.mkdir()
    docker(["--network=none", "--read-only", "--cap-drop=ALL", "--user", f"{os.getuid()}:{os.getgid()}",
            "--tmpfs", "/tmp:size=256m", "--tmpfs", "/out:size=96m,mode=1777",
            "-v", f"{engine}:/engine:ro", "-v", f"{bundle}:/bundle:ro", "-v", f"{output}:/frames",
            "-e", "HOME=/tmp", "-e", "TZ=UTC", "-e", "FLUTTER_TEST=true",
            IMAGE, "bash", "-ec", """
        for scene in "$@"; do
          for width in 800 1440; do
            for theme in light dark; do
              dest=/frames/$scene-$width-$theme
              mkdir "$dest"
              timeout -k 3 35 env SCENE=$scene WIDTH=$width THEME=$theme \
                /engine/flutter_tester --non-interactive --run-forever --disable-vm-service \
                --icu-data-file-path=/engine/icudtl.dat --flutter-assets-dir=/bundle /bundle/kernel_blob.bin
              mv /out/*.png "$dest/"
            done
          done
        done
    """, "replay", *scenes], 330)


def frames(folder):
    require(stat.S_ISDIR(folder.lstat().st_mode))
    paths = []
    for i in range(41):
        path = folder / f"{i}.png"
        if not path.exists():
            break
        info = path.lstat()
        require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and 0 < info.st_size <= 1500000)
        paths.append(path)
    require(12 <= len(paths) <= 40)
    return paths


def read(path, width):
    with Image.open(path, formats=["PNG"]) as image:
        require(image.size == (width, 1280 if width == 800 else 900) and not image.is_animated)
        return image.convert("RGB")


def difference(left, right):
    diff = ImageChops.difference(left, right)
    r, g, b = diff.split()
    return sum(ImageChops.lighter(ImageChops.lighter(r, g), b).histogram()[3:])


def compare(before, after, scenes):
    # Prefer settled states. A live ink change may only exist during a gesture.
    clips = {}
    for scene in scenes:
        views = {}
        for width, theme in VIEWS:
            key = f"{scene}-{width}-{theme}"
            a, b = [frames(root / key) for root in (before, after)]
            require(len(a) == len(b))
            pairs = list(zip(a, b))
            score = 0
            best = pairs[-1]
            for left, right in reversed(pairs):
                if left.read_bytes() == right.read_bytes():
                    continue
                delta = difference(read(left, width), read(right, width))
                if delta >= 4:
                    score, best = delta, (left, right)
                    break
            views[width, theme] = score, best, pairs
        if any(score for score, _, _ in views.values()):
            clips[scene] = views
    return clips


def movie(clips, folder):
    from PIL import ImageDraw, ImageFont
    font = ImageFont.truetype("DejaVuSans.ttf", 20)
    steps = []
    count = 0
    rate = 12

    def step(action, name="", view=None):
        row = dict(n=len(steps)+1, seconds=round(count/rate, 3), action=action, name=name, role="", result="tamam")
        if view:
            row["view"] = view
        steps.append(row)

    path = folder / "deneme.webm"
    command = ["ffmpeg", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "1152x720",
               "-r", str(rate), "-i", "-", "-an", "-pix_fmt", "yuv420p", "-c:v", "libvpx",
               "-deadline", "realtime", "-cpu-used", "5", "-b:v", "1800k", str(path)]
    with subprocess.Popen(command, stdin=subprocess.PIPE) as encoder:
        for scene, views in clips.items():
            for (width, theme), (_, _, pairs) in views.items():
                view = f"{width} {theme}"
                name = LABELS[scene] + (" · Dikey" if width == 800 else " · Yatay")
                name += " · " + ("Açık" if theme == "light" else "Koyu")
                step("observe", view=view)
                step("press", view=view)
                for pair in pairs:
                    canvas = Image.new("RGB", (1152, 720), "#121824")
                    draw = ImageDraw.Draw(canvas)
                    for column, source in enumerate(pair):
                        image = read(source, width)
                        image.thumbnail((568, 628), Image.Resampling.LANCZOS)
                        x = column*576 + 288
                        canvas.paste(image, (x-image.width//2, 360-image.height//2))
                        draw.text((x, 22), ("Önce", "Sonra")[column], font=font, anchor="mm")
                    draw.text((576, 696), name, font=font, anchor="mm")
                    encoder.stdin.write(canvas.tobytes())
                    count += 1
                step("verify", name, view)
                for _ in range(10):
                    encoder.stdin.write(canvas.tobytes())
                    count += 1
        encoder.stdin.close()
        require(encoder.wait(timeout=60) == 0)
    step("finish")
    require(count <= rate*45 and 1024 <= path.stat().st_size <= 24000000)
    raw = json.dumps(steps, ensure_ascii=False).encode()
    require(len(raw) <= 64000)
    (folder / "steps.json").write_bytes(raw)
    (folder / "status.json").write_text('{"status":"video","errors":0}')


def package(before, after, scenes, output):
    clips = compare(before, after, scenes)
    if not clips:
        return NO_CHANGE
    pictures, recording = output / "images", output / "record"
    pictures.mkdir()
    recording.mkdir()
    for width, theme in VIEWS:
        _, best, _ = max((views[width, theme] for views in clips.values()), key=lambda row: row[0])
        for phase, path in zip(("before", "after"), best):
            target = pictures / f"not--{theme}--{width}--{phase}.png"
            image = read(path, width)
            image.info.clear()
            image.save(target)
            require(target.stat().st_size <= 1500000)
    movie(clips, recording)
    return None


def main():
    base, head = resolve()
    root = Path(os.environ["RUNNER_TEMP"])
    with open(os.environ["GITHUB_OUTPUT"], "a") as out:
        print(f"head={head}", file=out)
    scenes = scenarios(git("diff", "--name-only", "-z", base, head).split("\0"))
    result = UNRELATED
    if scenes:
        print(", ".join(LABELS[s] for s in scenes), flush=True)
        result = FAILED
        try:
            with tempfile.TemporaryDirectory(dir=root) as tmp:
                work = Path(tmp)
                flutter = Path(os.environ["FLUTTER_ROOT"])
                sdk = work / "sdk"
                git("clone", "--local", "--no-hardlinks", str(flutter), str(sdk))
                require(git("-C", str(sdk), "rev-parse", "HEAD") == git("rev-parse", "HEAD:submodules/flutter"))
                for phase, commit in (("before", base), ("after", head)):
                    print(phase, "build", flush=True)
                    build(commit, work / phase, sdk)
                    print(phase, "replay", flush=True)
                    render(work / phase, work / (phase+"-frames"), scenes,
                           flutter / "bin/cache/artifacts/engine/linux-x64")
                result = package(work/"before-frames", work/"after-frames", scenes, work)
                if not result:
                    require(resolve() == (base, head))
                    (work/"record").rename(root/"record")
                    (work/"images").rename(root/"images")
                    with open(os.environ["GITHUB_OUTPUT"], "a") as out:
                        print("video=yes", file=out)
        except Exception:
            result = FAILED
    if result:
        (root/"images").mkdir()
        (root/"images/visual-failure.txt").write_text(result)
        print("::warning::" + result)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
        print(result or "Önce ve Sonra ile otomatik ekran kaydı hazır.", file=out)
    if result == FAILED:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
