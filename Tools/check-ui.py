#!/usr/bin/env python3
"""Run the catalog, accessibility and offscreen UI gates on macOS with Xcode."""
import argparse
import concurrent.futures
import itertools
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SUITE = ROOT / "Tests/UISnapshots"
LANGUAGES = ("zh-Hans", "en", "zh-Hant")
PAGES = "overview cleanup disk applications containers processes ports models assistants status doctor activity settings pro"
COMPONENTS = "budget contention load volume hud-idle hud-escort hud-critical"
VARIANTS = ("light/900", "light/1440", "dark/900", "dark/1440")
CASES = set("/".join(parts) for parts in itertools.product(
    (PAGES + " " + COMPONENTS).split(), LANGUAGES, VARIANTS))


def output(*command):
    return subprocess.check_output(command, text=True, cwd=ROOT).strip()


def catalog_tests():
    run = subprocess.run(["swift", "test", "--filter", "UILocalizationRegressionTests"],
                         cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    print(run.stdout, flush=True)
    run.check_returncode()
    if not re.search(r"Executed (?:[3-9]|\d{2,}) tests, with 0 failures", run.stdout):
        raise RuntimeError("Expected all three catalog XCTests to execute")


def static_tests(temp):
    lib = Path(output("xcrun", "--find", "swiftc")).parent.parent / "lib/swift/host"
    executable = temp / "audit"
    output("swiftc", "-I", lib, "-L", lib, "-Xlinker", "-rpath", "-Xlinker", lib,
           "Tools/AccessibilityAudit.swift", "-o", executable)
    summary, *issues = output(executable).splitlines()
    print(summary, flush=True)
    return issues


def build_probe(temp):
    # Link SwiftPM's testable module. A temporary bundle gives Bundle.main the
    # actual catalog translations, independently of the developer's language.
    products = Path(output("swift", "build", "--show-bin-path"))
    objects = list((products / "ExecutableModules").glob("CleanNest-*-testable.o"))
    if len(objects) != 1:
        raise RuntimeError("Expected one Xcode Swift Build CleanNest testable object")
    objects.extend(products / (name + ".o") for name in
                   ("CleanNestCore", "CleanNestMutation", "CleanNestThermalContract"))
    contents = temp / "Probe.app/Contents"
    executable = contents / "MacOS/Probe"
    executable.parent.mkdir(parents=True)
    (contents / "Info.plist").write_bytes(plistlib.dumps(dict(
        CFBundleIdentifier="org.cleannest.test.probe", CFBundleExecutable="Probe",
        CFBundlePackageType="APPL", CFBundleDevelopmentRegion="zh-Hans")))
    output("swift", "Tools/LocalizationExporter.swift", "Resources/Localizable.xcstrings", contents / "Resources")

    # Private HUD: compile its exact declaration in the probe's file scope.
    # Never instantiate the controller, which would display and persist an NSPanel.
    source = (ROOT / "Sources/CleanNest/ProFloatingHUD.swift").read_text()
    hud, = re.findall(r"^private struct ProFloatingCapsuleHUDView: View \{.*?^}", source, re.M | re.S)
    probe = temp / "Test.swift"
    probe.write_text("\n".join(p.read_text() for p in sorted(SUITE.glob("*.swift"))) + "\n" + hud)
    output("swiftc", "-O", "-parse-as-library", "-I", products, probe, *objects, "-lsqlite3", "-o", executable)
    return executable


def render(executable, home, lang, png):
    home.mkdir()
    env = dict(PATH="/usr/bin:/bin", HOME=str(home), CFFIXED_USER_HOME=str(home),
               TMPDIR=str(home), CLEANNEST_DEMO="1")
    if png:
        env["SNAPSHOT_OUTPUT"] = str(home)
    # No inherited credentials, user files, mounted volumes or outgoing sockets.
    profile = ('(version 1)(allow default)(deny file-read* file-write* '
               '(subpath "/Users") (subpath "/Volumes"))(deny network-outbound)')
    run = subprocess.run(["/usr/bin/sandbox-exec", "-p", profile, executable,
                          "-AppleLanguages", f"({lang})"], cwd=home, env=env, text=True,
                         stdout=subprocess.PIPE, timeout=900, check=True)
    rows = [json.loads(line[7:]) for line in run.stdout.splitlines() if line.startswith("RESULT ")]
    if any(row["id"].split("/")[1] != lang for row in rows):
        raise RuntimeError("Bundle language mismatch")
    print(f"{lang}: {len(rows)} renders", flush=True)
    return rows


def compare(rows, issues, strict):
    keys = {row["id"] for row in rows}
    if keys != CASES or len(rows) != len(CASES):
        raise RuntimeError(f"Incomplete or duplicate matrix: {len(rows)} rows, mismatches {keys ^ CASES}")
    known = (SUITE / "AccessibilityBaseline.txt").read_text().splitlines()
    baseline = json.loads((SUITE / "RenderBaseline.json").read_text())
    failures = []
    for issue in issues:
        print("AX", issue)
        if strict or issue not in known:
            failures.append(issue)
    for row in sorted(rows, key=lambda r: r["id"]):
        key = row["id"]
        page, lang, theme, width = key.split("/")
        probes = int(width) * {"900": 668, "1440": 900}[width]
        limit, peak = baseline["purple"][page + "/" + lang][VARIANTS.index(theme + "/" + width)]
        hits = row["purple"]
        if not row["frames"] or (page in PAGES.split() and row.get("contrast", 0) < 4.5):
            failures.append(f"{key} missing geometry or insufficient heading contrast")
        if hits:
            print(f"HSV {key} {hits}/{probes} ({100*hits/probes:.6f}%) {row['first']} peak={row['peak']}")
            if strict or hits > limit or row["peak"] > peak:
                failures.append(f"{key} purple hits/peak {hits}/{row['peak']}, baseline {limit}/{peak}")
        for field in ["errors", "risk"]:
            findings = row[field]
            accepted = list(baseline[field].get(key, []))
            for finding in findings:
                print(field, key, finding)
                if strict or finding not in accepted:
                    failures.append(f"{key} {finding}")
                else:
                    accepted.remove(finding)
    contrast = [row.get("contrast", 0) for row in rows if row["id"].split("/")[0] in PAGES.split()]
    print(f"{len(rows)} renders, {sum(r['frames'] for r in rows)} key frames, "
          f"{len(contrast)} title contrasts (min {min(contrast):.2f}), "
          f"{sum(r['purple'] > 0 for r in rows)} HSV-positive renders, "
          f"{len(issues)} static findings, {len(failures)} failures "
          f"({'strict' if strict else 'against reviewed baseline'})")
    if failures:
        raise SystemExit("\n".join(failures))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifacts", type=Path, help="New directory for JSON measurements and findings")
    parser.add_argument("--png", action="store_true", help="Also save 2x PNGs under --artifacts")
    parser.add_argument("--strict", action="store_true", help="Fail on known findings too")
    args = parser.parse_args()
    if args.png and not args.artifacts:
        parser.error("--png requires --artifacts")
    if args.artifacts:
        args.artifacts.mkdir(parents=True)
    os.environ["DEVELOPER_DIR"] = "/Applications/Xcode.app/Contents/Developer"
    with tempfile.TemporaryDirectory(prefix="cleannest-ui-", dir="/private/tmp") as directory:
        temp = Path(directory)
        catalog_tests()
        issues = static_tests(temp)
        executable = build_probe(temp)
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
            results = [pool.submit(render, executable, temp / lang, lang, args.png) for lang in LANGUAGES]
            rows = [row for future in results for row in future.result()]
        if args.artifacts:
            (args.artifacts / "results.json").write_text(json.dumps(
                dict(static=issues, renders=rows), ensure_ascii=False, indent=2) + "\n")
            if args.png:
                images = list(temp.glob("*/*.png"))
                if len(images) != len(CASES):
                    raise RuntimeError(f"Missing PNGs: got {len(images)}")
                for image in images:
                    shutil.copyfile(image, args.artifacts / image.name)
        compare(rows, issues, args.strict)


if __name__ == "__main__":
    main()
