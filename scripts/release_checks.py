"""Offline release checks. All failures are explicit, including under python -O."""
import hashlib
import json
import os
import plistlib
import stat
import xml.etree.ElementTree as ET
import shutil
import subprocess
from pathlib import Path
import re
import sys
import unicodedata


def require(condition, reason):
    if not condition:
        raise SystemExit(reason)


def sha256(path):
    require(not path.is_symlink() and path.is_file() and path.stat().st_size > 0,
            f"Missing or invalid artifact: {path}")
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def checksums(path, required, *, freeze=None, expected=None):
    require(not path.is_symlink() and path.is_file(), "Missing SHA256SUMS")
    raw = path.read_bytes()
    pin = hashlib.sha256(raw).hexdigest()
    require(expected is None or pin == expected, "SHA256SUMS changed after validation")
    rows = raw.removesuffix(b"\n").split(b"\n")
    table = {}
    seen = set()
    for number, row in enumerate(rows, 1):
        match = re.fullmatch(rb"([0-9a-f]{64}) [ *]([A-Za-z0-9][A-Za-z0-9._+-]*)", row)
        require(match, f"Malformed SHA256SUMS line {number}")
        digest, name = (value.decode("ascii") for value in match.groups())
        require(name.lower() not in seen, f"Duplicate SHA256SUMS entry: {name}")
        seen.add(name.lower())
        table[name] = digest
    for name in required:
        require(name in table, f"Missing SHA256SUMS entry: {name}")
    for name in table:
        artifact = path.parent / name
        require(sha256(artifact) == table[name], f"SHA256SUMS mismatch: {name}")
        if name == "CleanNestAgentRules.zip":
            require(artifact.stat().st_size <= 2097152, "Oversize rules archive")
    if freeze is not None:
        # Copy only after all rows pass. Keep scratch files and the mutable
        # manifest outside the artifact namespace. Never reread the source table.
        freeze.mkdir(mode=0o700)
        for name in table:
            shutil.copyfile(path.parent / name, freeze / name, follow_symlinks=False)
        sums = freeze / "SHA256SUMS"
        with sums.open("xb") as output:
            output.write(raw)
        checksums(sums, required, expected=pin)
    return table, pin


def snapshot(source, commit, root):
    listing = subprocess.check_output(["git", "-C", source, "ls-tree", "-rz", "--name-only", commit])
    expected = {os.fsdecode(name) for name in listing.split(b"\0") if name}
    links = {"build": root.parent / "products", ".build": root.parent / "swift"}
    for name, target in links.items():
        require((root / name).is_symlink() and os.readlink(root / name) == str(target)
                and target.is_dir() and not target.is_symlink(), f"Invalid output link: {name}")

    def files(directory):
        with os.scandir(directory) as entries:
            for entry in entries:
                path = Path(entry.path)
                if entry.is_dir(follow_symlinks=False):
                    yield from files(path)
                else:
                    yield str(path.relative_to(root))

    actual = set(files(root)) - set(links)
    require(actual == expected, f"Snapshot file list mismatch: {sorted(actual ^ expected)}")


def leaf(output):
    lines = [line.strip(" \t") for line in output.split("\n") if line.strip(" \t")]
    header = "Certificate Chain:"
    require(lines.count(header) == 1 and sum(line.startswith("1.") for line in lines) == 1,
            "Missing or ambiguous Installer certificate chain")
    index = lines.index(header) + 1
    require(index < len(lines), "Empty certificate chain")
    match = re.fullmatch(r"1\. Developer ID Installer: (.+) \(NC33STD88A\)", lines[index])
    require(match, "Unexpected Installer signer")
    name = match.group(1)
    require(name == name.strip() and unicodedata.category(name[0])[0] in "LN"
            and all(unicodedata.category(c)[0] in "LMN" or c in " .,'’&_-" for c in name),
            "Invalid Installer signer name")


def component_plist(source, destination):
    with source.open("rb") as stream:
        entries = plistlib.load(stream)
    require(isinstance(entries, list) and len(entries) == 1, "Expected exactly one component")
    app = entries[0]
    require(app.get("RootRelativeBundlePath") == "CleanNest.app"
            and app.get("BundleIsRelocatable") is False
            and app.get("BundleHasStrictIdentifier") is True
            and app.get("BundleIsVersionChecked") is True
            and app.get("BundleOverwriteAction") == "upgrade", "Invalid CleanNest component policy")
    with destination.open("xb") as stream:
        plistlib.dump(entries, stream)


def installer(expanded, version, build):
    components = list(expanded.glob("*.pkg"))
    require(len(components) == 1, "Expected exactly one component package")
    component = components[0]
    require(component.is_dir() and not component.is_symlink(), "Invalid package directory")
    info = ET.parse(component / "PackageInfo").getroot()
    require(info.tag == "pkg-info" and info.get("identifier") == "com.zone.cleannest.pkg"
            and info.get("version") == version and info.get("install-location") == "/Applications"
            and info.get("relocatable") == "false" and not info.findall("./relocate/*"),
            "Installer must be non-relocatable under /Applications")
    bundles = info.findall("./bundle")
    require(len(bundles) == 1 and bundles[0].get("id") == "com.zone.cleannest"
            and bundles[0].get("path") in ("./CleanNest.app", "CleanNest.app")
            and bundles[0].get("CFBundleShortVersionString") == version
            and bundles[0].get("CFBundleVersion") == build, "Unexpected app identity")
    for key in ("strict-identifier", "upgrade-bundle", "bundle-version"):
        require([node.get("id") for node in info.findall(f"./{key}/bundle")] == ["com.zone.cleannest"],
                f"Missing or ambiguous {key} for CleanNest")
    scripts = component / "Scripts"
    require(scripts.is_dir() and not scripts.is_symlink(), "Invalid Scripts directory")
    for name, mode in (("preinstall", 0o755), ("postinstall", 0o755), ("common.sh", 0o644)):
        if name != "common.sh":
            require([node.get("file") for node in info.findall(f"./scripts/{name}")] == [f"./{name}"],
                    f"Installer does not invoke {name}")
        target = scripts / name
        source = Path(__file__).parent / "installer" / "scripts" / name
        require(not target.is_symlink() and target.is_file() and stat.S_IMODE(target.stat().st_mode) == mode
                and sha256(target) == sha256(source), f"Invalid installer script or permissions: {name}")


def livecheck(data):
    require(isinstance(data, dict), "livecheck: expected release object")
    for field in ("draft", "prerelease"):
        require(data.get(field) is False, f"livecheck: {field} must be false")
    assets = data.get("assets")
    require(isinstance(assets, list) and all(isinstance(a, dict) for a in assets),
            "livecheck: invalid assets")
    packages = [a for a in assets if str(a.get("name", "")).lower().endswith(".pkg")]
    require(len(packages) == 1, f"livecheck: expected one pkg, got {len(packages)}")
    pkg = packages[0]
    match = re.fullmatch(r"CleanNest-([0-9]+\.[0-9]+\.[0-9]+)-([0-9]+)\.pkg", pkg["name"])
    require(match, "livecheck: invalid pkg filename")
    version, build = match.groups()
    require(data.get("tag_name") == "v" + version, "livecheck: tag mismatch")
    require(pkg.get("state") == "uploaded", "livecheck: state must be uploaded")
    require(re.fullmatch(r"sha256:[0-9a-f]{64}", str(pkg.get("digest", ""))),
            "livecheck: missing or invalid lowercase sha256 digest")
    print(f"{version},{build}")


def provenance(directory, commit, version, build, mode, *names):
    data = json.loads((directory / "PROVENANCE.json").read_bytes())
    sums = directory / "SHA256SUMS"
    table, pin = checksums(sums, names)
    require(set(table) == set(names), "Unexpected candidate artifacts")
    table["SHA256SUMS"] = pin
    require(data["schemaVersion"] == 3 and data["product"] == "CleanNest"
            and data["version"] == version and type(data["build"]) is int and data["build"] == int(build)
            and data["source"]["commit"] == commit and re.fullmatch("[0-9a-f]{40}", commit)
            and data["trust"]["gateStatus"] == mode, "Provenance identity mismatch")
    if mode == "distribution-candidate":
        require(data["source"]["dirty"] is False and data["trust"]["blockers"] == []
                and data["trust"]["signingClass"] == "developer-id"
                and data["trust"]["notarization"] == data["trust"]["pkgNotarization"] == "stapled",
                "Invalid distribution trust record")
    expected = [{"name": name, "sha256": digest} for name, digest in table.items()]
    require(data["artifacts"] == expected, "Provenance artifact mismatch")


if __name__ == "__main__":
    action, *args = sys.argv[1:]
    if action == "leaf":
        leaf(sys.stdin.buffer.read().decode("utf-8"))
    elif action == "component":
        component_plist(Path(args[0]), Path(args[1]))
    elif action == "installer":
        installer(Path(args[0]), args[1], args[2])
    elif action == "livecheck":
        livecheck(json.loads(Path(args[0]).read_bytes()))
    elif action == "sums":
        table, _ = checksums(Path(args[0]), args[1:])
        print(" ".join(table[name] for name in args[1:]))
    elif action == "freeze":
        table, pin = checksums(Path(args[0]), args[2:], freeze=Path(args[1]))
        print(pin, *(table[name] for name in args[2:]))
    elif action == "snapshot":
        snapshot(args[0], args[1], Path(args[2]))
    elif action == "provenance":
        provenance(Path(args[0]), *args[1:])
    else:
        raise SystemExit("Unknown release check")
