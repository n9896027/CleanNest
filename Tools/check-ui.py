#!/usr/bin/env python3
"""Run the catalog, accessibility and offscreen UI gates on macOS with Xcode."""
import argparse
import concurrent.futures
import contextlib
import io
import itertools
import json
import math
import os
from pathlib import Path
import plistlib
import re
import shutil
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SUITE = ROOT / "Tests/UISnapshots"
LANGUAGES = ("zh-Hans", "en", "zh-Hant")
PAGES = "overview cleanup disk applications containers processes ports models assistants status doctor activity settings pro"
COMPONENTS = "budget contention load volume hud-idle hud-escort hud-critical wafer-lifted silicon-rig model-relief storage-review"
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
    for row in rows:
        # The Swift probe uses a neutral field name so the source stays free of
        # palette-style member names. Keep the baseline schema stable here.
        if "saturatedAccent" in row:
            row["purple"] = row.pop("saturatedAccent")
    if any(row["id"].split("/")[1] != lang for row in rows):
        raise RuntimeError("Bundle language mismatch")
    print(f"{lang}: {len(rows)} renders", flush=True)
    control, = [line.split(maxsplit=3) for line in run.stdout.splitlines() if line.startswith("CONTROL ")]
    _, count, peak, first = control
    return rows, dict(purple=int(count), peak=int(peak), first=first)


def compare(rows, issues, strict, known=None, baseline=None):
    keys = {row["id"] for row in rows}
    if keys != CASES or len(rows) != len(CASES):
        raise RuntimeError(f"Incomplete or duplicate matrix: {len(rows)} rows, mismatches {keys ^ CASES}")
    if known is None:
        known = (SUITE / "AccessibilityBaseline.txt").read_text().splitlines()
    if baseline is None:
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
        if not (row["frames"] > 0 and 0 <= row["minX"] < row["maxX"] <= int(width)):
            failures.append(f"{key} missing or out-of-bounds geometry")
        if page in PAGES.split() and not (4.5 <= row.get("contrast", 0) <= 21):
            failures.append(f"{key} insufficient heading contrast")
        # Bitmap.scan applies H ∈ [260°, 310°], S > 0.25 and V >= 0.16 per sample.
        if not (0 <= hits <= probes and (math.ceil(255 * 0.16) <= row["peak"] <= 255
                                        if hits else row["peak"] == 0)):
            failures.append(f"{key} inconsistent HSV result")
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
          f"{sum(len(r['errors']) for r in rows)} render errors, "
          f"{sum(len(r['risk']) for r in rows)} text risks, "
          f"{len(issues)} static findings, {len(failures)} failures "
          f"({'strict' if strict else 'against reviewed baseline'})")
    if failures:
        raise SystemExit("\n".join(failures))


def negative_controls(swatch):
    """Prove both baseline and strict modes reject the intended regressions."""
    # Downsampling can slightly change edge RGBs and the interior peak.
    if not (swatch["purple"] == 16 and swatch["peak"] >= 200 and swatch["first"].startswith("2,2 rgb(")):
        raise RuntimeError(f"Unexpected synthetic purple block: {swatch}")
    key = "cleanup/en/light/900"
    rows = [dict(id=k, frames=1, minX=0, maxX=900, contrast=5, purple=0,
                 peak=0, first="", errors=[], risk=[]) for k in [key, *sorted(CASES - {key})]]
    known = ["reviewed AX finding"]
    limits = {k.rsplit("/", 2)[0]: [(0, 0)] * len(VARIANTS) for k in CASES}
    limits["cleanup/en"][0] = (1, 80)
    baseline = dict(purple=limits, errors={}, risk={})

    def changed(**values):
        return [dict(rows[0], **values), *rows[1:]]

    tests = [
        ([], [], True, "Incomplete or duplicate"),
        (rows[1:], [], True, "Incomplete or duplicate"),
        (rows + rows[:1], [], True, "Incomplete or duplicate"),
        (rows, ["new AX finding"], False, "new AX finding"),
        (rows, known, True, known[0]),
        (changed(purple=2, peak=80), [], False, "purple hits/peak"),
        (changed(purple=1, peak=81), [], False, "purple hits/peak"),
        (changed(frames=0), [], True, "geometry"),
        (changed(contrast=4.49), [], True, "heading contrast"),
        (changed(errors=["sidebar overflow"]), [], False, "sidebar overflow"),
        (changed(risk=["truncated pill"]), [], False, "truncated pill"),
        (changed(**swatch), [], True, "purple hits/peak 16/"),
    ]
    with contextlib.redirect_stdout(io.StringIO()):
        compare(rows, [], True, known, baseline)
        compare(changed(purple=1, peak=80), known, False, known, baseline)
        for data, findings, strict, reason in tests:
            try:
                compare(data, findings, strict, known, baseline)
            except (RuntimeError, SystemExit) as error:
                if reason not in str(error):
                    raise
            else:
                raise RuntimeError(f"Comparator accepted negative control: {reason}")
    print(f"{len(tests)} negative controls rejected, including visible purple block {swatch}")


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
            batches, controls = zip(*(future.result() for future in results))
            rows = list(itertools.chain.from_iterable(batches))
        if not all(control == controls[0] for control in controls):
            raise RuntimeError("Inconsistent synthetic purple measurements across languages")
        negative_controls(controls[0])
        if args.artifacts:
            (args.artifacts / "results.json").write_text(json.dumps(
                dict(static=issues, renders=rows), ensure_ascii=False, indent=2) + "\n")
            if args.png:
                for case in CASES:
                    _, lang, _, width = case.split("/")
                    image = temp / lang / (case.replace("/", "-") + ".png")
                    with image.open("rb") as file:
                        header = file.read(24)
                    size = {"900": (1800, 1336), "1440": (2880, 1800)}[width]
                    if not header.startswith(b"\x89PNG\r\n\x1a\n") or struct.unpack(">II", header[16:]) != size:
                        raise RuntimeError(f"Invalid 2x PNG: {case}")
                    shutil.copyfile(image, args.artifacts / image.name)
                print(f"{len(CASES)} verified 2x PNGs")
        compare(rows, issues, args.strict)


if __name__ == "__main__":
    main()
