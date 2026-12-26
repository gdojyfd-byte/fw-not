"""Run inside the keyless test container. Return only named build outputs via stdout."""

import base64
import filecmp
import json
import re
import subprocess
import sys
from pathlib import Path

SOURCE = Path("/source")
YAML = re.compile(r"lib/i18n/[a-zA-Z0-9_-]+\.i18n\.yaml")
SLANG = re.compile(r"lib/i18n/strings(?:_[a-zA-Z0-9_]+)?\.g\.dart")
SCREEN_TEST = "test/screenshot_goldens_test.dart"
SCREENS = {
    f"metadata/en-US/images/{folder}Screenshots/{page}.png": f"Screenshots: {page} for {device} in en"
    for folder, device in (("flathub", "flathub"), ("iphone", "iphone"), ("phone", "androidPhone"))
    for page in ("1_home", "2_editor", "3_login", "4_settings")
}


class UnexpectedImage(Exception):
    pass


def mismatches(rows, expected):
    names, pixels, failures = {}, {}, set()
    for row in rows:
        if row["type"] == "testStart":
            names[row["test"]["id"]] = row["test"]["name"]
        elif row["type"] == "print":
            match = re.search(r'Golden "\.\./(metadata/[^"]+\.png)": Pixel test failed:', row["message"])
            if match:
                path = match[1]
                if path not in expected or names[row["testID"]] != SCREENS[path]:
                    raise UnexpectedImage
                pixels[row["testID"]] = path
        elif row["type"] == "testDone" and row["result"] != "success":
            failures.add(row["testID"])
    if not failures or failures != pixels.keys():
        raise ValueError("Görüntü dışı test hatası")
    return set(pixels.values())


def changed_images():
    def images(root):
        return {str(p.relative_to(root)) for p in (root / "metadata").rglob("*.png")}

    paths = images(SOURCE)
    if paths != images(Path(".")):
        raise UnexpectedImage
    return {p for p in paths if not filecmp.cmp(p, SOURCE / p, shallow=False)}


def screenshots(expected):
    # First compare every standard device, then update only actual pixel failures.
    command = ["flutter", "test", "--no-pub", "-r", "expanded", SCREEN_TEST]
    log = Path("/tmp/screens.json")
    check = subprocess.run([*command, f"--file-reporter=json:{log}"], stdout=sys.stderr)
    if changed_images():
        raise UnexpectedImage
    if not check.returncode:
        return set()
    with log.open() as stream:
        paths = mismatches(map(json.loads, stream), expected)
    pattern = "^(?:" + "|".join(SCREENS[p] for p in sorted(paths)) + ")$"
    subprocess.run([*command, "--name", pattern, "--update-goldens"], stdout=sys.stderr, check=True)
    if changed_images() != paths:
        raise UnexpectedImage
    return paths


def generate(translate, expected):
    result = {}
    if translate:
        subprocess.run(["dart", "run", "slang"], stdout=sys.stderr, check=True)
        for file in Path("lib/i18n").glob("strings*.g.dart"):
            if SLANG.fullmatch(str(file)) and (not (SOURCE / file).exists()
                                               or file.read_bytes() != (SOURCE / file).read_bytes()):
                result[str(file)] = base64.b64encode(file.read_bytes()).decode()
    if expected:
        for path in screenshots(expected):
            result[path] = base64.b64encode(Path(path).read_bytes()).decode()
    return result


if __name__ == "__main__":
    try:
        print(json.dumps(generate(sys.argv[1] == "slang", set(sys.argv[2:]))))
    except UnexpectedImage:
        sys.exit(42)
