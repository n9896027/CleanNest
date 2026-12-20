"""Offline release checks. All failures are explicit, including under python -O."""
import hashlib
import json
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


def checksums(path, required, verify_all=False):
    require(not path.is_symlink() and path.is_file(), "Missing SHA256SUMS")
    rows = path.read_bytes().removesuffix(b"\n").split(b"\n")
    table = {}
    seen = set()
    for number, row in enumerate(rows, 1):
        match = re.fullmatch(rb"([0-9a-f]{64}) [ *]([A-Za-z0-9][A-Za-z0-9._+-]*)", row)
        require(match, f"Malformed SHA256SUMS line {number}")
        digest, name = (value.decode("ascii") for value in match.groups())
        require(name.lower() not in seen, f"Duplicate SHA256SUMS entry: {name}")
        seen.add(name.lower())
        table[name] = digest
    for name in set(required).union(table if verify_all else []):
        require(name in table, f"Missing SHA256SUMS entry: {name}")
        artifact = path.parent / name
        require(sha256(artifact) == table[name], f"SHA256SUMS mismatch: {name}")
        if name == "CleanNestAgentRules.zip":
            require(artifact.stat().st_size <= 2097152, "Oversize rules archive")
    return table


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
    table = checksums(sums, names, verify_all=True)
    require(set(table) == set(names), "Unexpected candidate artifacts")
    table["SHA256SUMS"] = sha256(sums)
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
    elif action == "livecheck":
        livecheck(json.loads(Path(args[0]).read_bytes()))
    elif action == "sums":
        table = checksums(Path(args[0]), args[1:])
        print(" ".join(table[name] for name in args[1:]))
    elif action == "provenance":
        provenance(Path(args[0]), *args[1:])
    else:
        raise SystemExit("Unknown release check")
