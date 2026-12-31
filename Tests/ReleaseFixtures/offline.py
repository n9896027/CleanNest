"""Run real release scripts against only disposable files and offline doubles."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SAMPLES = json.loads((HERE / "leaf.json").read_bytes())
PKG = "CleanNest-1.2.3-4.pkg"
ZIP = "CleanNest-1.2.3-4.zip"
RULE = "CleanNestAgentRules.zip"
BUILD = "scripts/build-installer.sh"
VERIFY = "scripts/verify-release-candidate.sh"
SYNC = "scripts/sync-release-metadata.sh"
PUBLISH = "scripts/publish-release-mirror.sh"
STUB = r"""#!/bin/bash
set -eu
tool="${0##*/}"
case "$tool" in
  python3) exec /usr/bin/python3 -O "$@" ;;
  xcodebuild|spctl|hdiutil) exit 0 ;;
  xcrun)
    if [[ "${1-}" == metal-readobj ]]; then
      target="${!#}"
      [[ -s "$target" ]] || { echo "metal-readobj: missing or empty $target" >&2; exit 1; }
      content="$(cat "$target")"
      if [[ "${BAD_METALLIB-}" == corrupt || "$content" == *corrupt* ]]; then
        echo "metal-readobj: invalid MetalLib header" >&2
        exit 1
      fi
      if [[ "${BAD_METALLIB-}" == target || "$content" == *macos27* ]]; then
        printf 'MetalLibHeader {\n  MagicWord: MTLB\n  Platform: METALLIB_PLATFORM_MACOS (0x1)\n  PlatformMajor: 27\n  PlatformMinor: 3\n}\n'
      else
        printf 'MetalLibHeader {\n  MagicWord: MTLB\n  Platform: METALLIB_PLATFORM_MACOS (0x1)\n  PlatformMajor: 14\n  PlatformMinor: 0\n}\n'
      fi
    fi
    exit 0 ;;
  pgrep) exit 1 ;;
  codesign)
    target="${!#}"
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --test-requirement)
          shift
          [[ $# -gt 0 ]] || { echo 'invalid requirement specification' >&2; exit 1; }
          [[ "$1" == =* && "$1" != ==* ]] || { echo "$1: No such file or directory" >&2; echo 'invalid requirement specification' >&2; exit 1; }
          printf '%s\n' "$1" >> "$STATE/codesign-test-requirements" ;;
        --test-requirement=*)
          req="${1#--test-requirement=}"
          [[ "$req" == =* && "$req" != ==* ]] || { echo "$req: No such file or directory" >&2; echo 'invalid requirement specification' >&2; exit 1; }
          printf '%s\n' "$req" >> "$STATE/codesign-test-requirements" ;;
      esac
      shift
    done
    if [[ "$target" == *"/Contents/MacOS/CleanNestMCP" ]]; then
      if [[ "$target" == *"/expanded/"* && "${TAMPER_PKG_MCP_ID-}" == 1 ]]; then
        echo 'Identifier=CleanNestMCP' >&2
      elif [[ "$target" != *"/expanded/"* && "${BAD_MCP_IDENTIFIER-}" == 1 ]]; then
        echo 'Identifier=CleanNestMCP' >&2
      else
        echo 'Identifier=com.zone.cleannest.mcp' >&2
      fi
    fi
    echo 'Authority=Developer ID Application: Fixture' ;;
  security)
    # Model each command separately. A second echo after grep -q has
    # matched the first can race a closed pipe under set -o pipefail.
    case "$1" in
      find-identity)
        printf '"%s"\n' "${FIXTURE_IDENTITY-$CLEANNEST_CODESIGN_IDENTITY}"
        # Exceed the pipe buffer after a match so a short-reading grep
        # reliably breaks the producer under pipefail.
        if [[ ${LONG_IDENTITY_LIST-} == 1 ]]; then printf '%262144s\n' ''; fi
        exit "${IDENTITY_EXIT:-0}" ;;
      find-certificate) printf 'SHA-1 hash\n' ;;
      *) exit 1 ;;
    esac ;;
  plutil) if [[ $2 == CFBundleVersion ]]; then echo "${NUMBER-4}"; else echo "${VERSION-1.2.3}"; fi ;;
  otool) echo __info_plist ;;
  lipo) echo 'x86_64 arm64' ;;
  pkgutil)
    if [[ "$1" == --check-signature ]]; then
      if [[ "${MUTATE-}" == sums ]]; then
        sed -i '' '$d' "${2%/*}/SHA256SUMS"
      fi
      printf '%s\n' "$LEAF"
      printf '%s\n' "$DIAGNOSTIC" >&2
      exit "${PKG_EXIT:-0}"
    elif [[ "$1" == --expand || "$1" == --expand-full ]]; then
      mkdir -p "$3/CleanNest.pkg/Scripts"
      cat > "$3/CleanNest.pkg/PackageInfo" <<EOF
<pkg-info identifier="com.zone.cleannest.pkg" install-location="/Applications" version="1.2.3" relocatable="false">
<bundle id="com.zone.cleannest" path="./CleanNest.app" CFBundleShortVersionString="1.2.3" CFBundleVersion="4"/>
<strict-identifier><bundle id="com.zone.cleannest"/></strict-identifier>
<upgrade-bundle><bundle id="com.zone.cleannest"/></upgrade-bundle>
<bundle-version><bundle id="com.zone.cleannest"/></bundle-version>
<scripts><preinstall file="./preinstall"/><postinstall file="./postinstall"/></scripts></pkg-info>
EOF
      cp scripts/installer/scripts/* "$3/CleanNest.pkg/Scripts/"
      chmod 0644 "$3/CleanNest.pkg/Scripts/common.sh"
      chmod 0755 "$3/CleanNest.pkg/Scripts/preinstall" "$3/CleanNest.pkg/Scripts/postinstall"
      if [[ "$1" == --expand-full ]]; then
        mkdir -p "$3/CleanNest.pkg/Payload/CleanNest.app/Contents/Resources" \
          "$3/CleanNest.pkg/Payload/CleanNest.app/Contents/MacOS"
        if [[ "${DROP_PKG_MCP-}" != 1 ]]; then
          printf '#!/bin/sh\nexit 0\n' > "$3/CleanNest.pkg/Payload/CleanNest.app/Contents/MacOS/CleanNestMCP"
          chmod +x "$3/CleanNest.pkg/Payload/CleanNest.app/Contents/MacOS/CleanNestMCP"
        fi
        if [[ "${DROP_PKG_METALLIB-}" != 1 ]]; then
          if [[ "${TAMPER_PKG_METALLIB-}" == target ]]; then
            printf 'MTLB-fixture-macos27\n' > "$3/CleanNest.pkg/Payload/CleanNest.app/Contents/Resources/CNShaders.metallib"
          elif [[ "${TAMPER_PKG_METALLIB-}" == corrupt ]]; then
            printf 'corrupt\n' > "$3/CleanNest.pkg/Payload/CleanNest.app/Contents/Resources/CNShaders.metallib"
          elif [[ -f build/CleanNest.app/Contents/Resources/CNShaders.metallib ]]; then
            cp build/CleanNest.app/Contents/Resources/CNShaders.metallib \
              "$3/CleanNest.pkg/Payload/CleanNest.app/Contents/Resources/CNShaders.metallib"
          fi
        fi
      fi
      case "${BAD_COMPONENT-}" in
        relocatable) sed -i '' 's/relocatable="false"/relocatable="true"/' "$3/CleanNest.pkg/PackageInfo" ;;
        strict) sed -i '' '/strict-identifier/d' "$3/CleanNest.pkg/PackageInfo" ;;
        mode) chmod 0775 "$3/CleanNest.pkg/Scripts/postinstall" ;;
      esac
    fi ;;
  pkgbuild)
    has_plist=0; has_scripts=0
    for arg in "$@"; do
      [[ "$arg" == --component-plist ]] && has_plist=1
      [[ "$arg" == --scripts ]] && has_scripts=1
    done
    [[ "$has_plist" == 1 && "$has_scripts" == 1 ]] || { echo "missing --component-plist or --scripts" >&2; exit 1; }
    printf '%s' "$tool" > "${!#}" ;;
  productbuild|ditto) printf '%s' "$tool" > "${!#}" ;;
  swift)
    if [[ $1 == Tools/SBOMGenerator.swift ]]; then
      test ! -e ignored-input
      test "$PWD" != "$REPO"
      echo '{}' > "$3"
      case "${MUTATE-}" in
        index) echo staged > "$REPO/changed"; git -C "$REPO" add changed ;;
        snapshot) echo changed >> build.sh ;;
        snapshot-new) mkdir -p Sources/Fixture; echo injected > Sources/Fixture/New.swift ;;
        snapshot-ignored) touch ignored-input ;;
        snapshot-link) rm .build; ln -s "$OUT" .build ;;
        dirty) echo dirty >> "$REPO/build.sh" ;;
        untracked) touch "$REPO/changed" ;;
        head) git -C "$REPO" commit --allow-empty -qm changed ;;
        status) touch "$STATE/status-fail" ;;
      esac
    elif [[ $1 == --version ]]; then echo Swift; fi ;;
  git)
    if [[ "$*" == *status* && -f "$STATE/status-fail" ]]; then exit 9; fi
    exec /usr/bin/git "$@" ;;
  shasum)
    /usr/bin/shasum "$@"
    if [[ "${BAD_SUM-}" == 1 ]]; then echo 'bad line'; fi
    if [[ "${MUTATE-}" == archive && "$PWD" == "$OUT" && "$*" == *spdx* ]]; then
      echo tamper >> "$OUT/CleanNest-1.2.3-4.zip"
    fi ;;
  npx|cmp)
    if [[ $tool == npx && $3 == --version ]]; then echo "${WRANGLER_VERSION-4.50.0}"; exit; fi
    if [[ $tool == npx ]]; then
      [[ $1 == --no-install && $2 == wrangler && $3 == r2 && $4 == object && $7 == --remote ]]
      op=$5
      obj="$STATE/r2/$6"
      mkdir -p "${obj%/*}"
    else op=cmp; fi
    echo "$op" >> "$STATE/events"
    step=$(( $(wc -l < "$STATE/events") ))
    if [[ $step == "${FAIL_AT-}" || $step == "${FAIL_AGAIN-}" ]]; then
      if [[ "$op" == put ]]; then cp "$9" "$obj"; fi
      if [[ "${CONFLICT-}" == 1 ]]; then echo foreign > "$obj"; fi
      if [[ "${LOG_FAILURE-}" == 1 ]]; then
        for log in "$OUT"/mirror-recovery-*/status.log; do
          if [[ -f "$log" ]]; then mv "$log" "$log.saved"; mkdir "$log"; fi
        done
      fi
      exit "${FAIL_CODE-2}"
    fi
    case "$op" in
      put) cp "$9" "$obj" ;;
      get) if [[ ! -f "$obj" ]]; then echo NoSuchKey >&2; exit 1; fi; cp "$obj" "$9" ;;
      delete) rm "$obj" ;;
      cmp) exec /usr/bin/cmp "$@" ;;
      *) exit 99 ;;
    esac ;;
  *) exit 98 ;;
esac
"""
APP = r"""#!/bin/bash
set -eu
rm -rf build/CleanNest.app
app=build/CleanNest.app/Contents
for bin in MacOS/CleanNest MacOS/CleanNestMCP Helpers/cleannest Helpers/CleanNestThermalHelper \
 Library/LoginItems/CleanNestLoginItem.app/Contents/MacOS/CleanNestLoginItem \
 XPCServices/CleanNestScanner.xpc/Contents/MacOS/CleanNestScanner \
 PlugIns/CleanNestWidgets.appex/Contents/MacOS/CleanNestWidgets; do
  mkdir -p "$app/${bin%/*}"
  cat > "$app/$bin" <<'CLI'
#!/bin/sh
echo '{"version":"1.2.3","build":"4"}'
CLI
  chmod +x "$app/$bin"
done
mkdir -p "$app/Resources"
if [[ "${SKIP_METALLIB-}" != 1 ]]; then
  if [[ "${BAD_METALLIB-}" == target ]]; then
    printf 'MTLB-fixture-macos27\n' > "$app/Resources/CNShaders.metallib"
  elif [[ "${BAD_METALLIB-}" == corrupt ]]; then
    printf 'corrupt\n' > "$app/Resources/CNShaders.metallib"
  else
    printf 'MTLB-fixture-macos14\n' > "$app/Resources/CNShaders.metallib"
  fi
fi
"""


def check(value, message):
    if not value:
        raise RuntimeError(message)


def executable(path, body):
    path.write_text(body)
    path.chmod(0o755)


class Fixture:
    def __init__(self, tmp):
        self.state = tmp
        self.repo = tmp / "repo"
        self.out = tmp / "candidate"
        self.out.mkdir()
        tools = tmp / "bin"
        tools.mkdir()
        scripts = self.repo / "scripts"
        scripts.mkdir(parents=True)
        for item in (BUILD, VERIFY, SYNC, PUBLISH, "scripts/release_checks.py", "scripts/release_mirror.py"):
            shutil.copy2(ROOT / item, scripts)
        shutil.copytree(ROOT / "scripts/installer", scripts / "installer")
        (scripts / "check-thermal-helper-bundle.sh").write_text("verify_thermal_helper_bundle() { return 0; }\n")
        shaders = self.repo / "Sources/CleanNest/Shaders"
        shaders.mkdir(parents=True)
        (shaders / "CNShaders.metal").write_text("// fixture metal shader\n")
        executable(self.repo / "build.sh", APP)
        (self.repo / ".gitignore").write_text("build/\nignored-input\n")
        (self.repo / "ignored-input").touch()
        for tool in ("python3 swift git plutil lipo otool codesign security pkgutil pkgbuild productbuild ditto "
                     "pgrep xcrun spctl xcodebuild hdiutil npx cmp shasum").split():
            executable(tools / tool, STUB)
        self.env = dict(PATH=f"{tools}:/usr/bin:/bin", HOME=str(tmp), TMPDIR=str(tmp),
                        GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null",
                        REPO=str(self.repo), STATE=str(tmp), OUT=str(self.out),
                        CLEANNEST_CODESIGN_IDENTITY="Developer ID Application: Fixture",
                        CLEANNEST_INSTALLER_IDENTITY="Developer ID Installer: Fixture",
                        CLEANNEST_REQUIRE_DISTRIBUTION="1", CLEANNEST_UNIVERSAL="0",
                        CLEANNEST_RELEASE_OUTPUT_DIR=str(self.out), CLEANNEST_DISABLE_WIDGET_AUTODISCOVERY="1",
                        LEAF=SAMPLES[0][1], DIAGNOSTIC="", PYTHONOPTIMIZE="1")
        for args in (["init", "-q"], ["config", "user.name", "Fixture"],
                     ["config", "user.email", "test@example.invalid"], ["add", "."], ["commit", "-qm", "initial"]):
            self.run("git", *args)
        self.args = ["--candidate-dir", str(self.out)]
        self.sums = self.out / "SHA256SUMS"
        self.latest = self.out / "latest.json"
        self.events = tmp / "events"
        self.bucket = tmp / "r2" / "cleannest-releases" / "releases"
        self.pointers = [self.bucket / "latest/download" / RULE, self.bucket / "latest.json"]

    def run(self, *args, ok=True, **env):
        result = subprocess.run(args, cwd=self.repo, env={**self.env, **env},
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=40)
        check((result.returncode == 0) == ok, f"{args} {env} returned {result.returncode}\n{result.stdout}")
        return result.stdout

    def assets(self):
        rows = []
        for name in (PKG, ZIP, RULE, "extra-1.2.3.spdx.json"):
            data = name.encode()
            (self.out / name).write_bytes(data)
            rows.append(f"{hashlib.sha256(data).hexdigest()}  {name}\n")
        self.sums.write_text("".join(rows))
        self.run(SYNC, *self.args, "--use-mirror", "--manifest-out", self.latest)
        return rows

    def gates(self):
        rows = self.assets()
        self.run(BUILD, LONG_IDENTITY_LIST="1")
        for fault in (dict(FIXTURE_IDENTITY="Developer ID Application: Other"), dict(IDENTITY_EXIT="1")):
            out = self.run(BUILD, ok=False, **fault)
            check("没有找到 App 签名身份" in out, out)
        self.run(BUILD, BAD_SUM="1", ok=False)
        for fault in ("relocatable", "strict", "mode"):
            self.run(BUILD, BAD_COMPONENT=fault, ok=False)
        for cmd in [BUILD, VERIFY, SYNC, PUBLISH]:
            arguments = [] if cmd in (BUILD, VERIFY) else self.args
            self.run(cmd, *arguments, VERSION="1.2x3", ok=False)
            self.run(cmd, *arguments, NUMBER="4x", ok=False)
        for valid, sample in SAMPLES:
            self.run(BUILD, LEAF=sample, ok=valid)
        self.run(BUILD, LEAF="", DIAGNOSTIC=SAMPLES[0][1], ok=False)
        self.run(BUILD, PKG_EXIT="1", ok=False)
        for flag in ["--test-count", "--components", "--l10n-keys", "--mcp-tools"]:
            self.run(SYNC, *self.args, flag, "1,2", ok=False)
        self.run(SYNC, *self.args, "--test-count", "1,234", "--components", "7 / 7")
        self.run(PUBLISH, *self.args, "--bucket", "../bad", ok=False)
        for valid, sample in SAMPLES:
            self.run(PUBLISH, *self.args, "--dry-run", LEAF=sample, ok=valid)
        self.run(PUBLISH, *self.args, "--dry-run", LEAF="", DIAGNOSTIC=SAMPLES[0][1], ok=False)
        self.run(PUBLISH, *self.args, "--dry-run", PKG_EXIT="3", ok=False)
        for table, valid in [
            (rows, True), ([r.replace("  ", " *") for r in rows], True),
            (rows + [rows[0].replace("  ", " *")], False), (rows + [rows[0]], False),
            (rows + [rows[0].replace(PKG, "./" + PKG)], False),
            (rows + [rows[0].replace(PKG, "more fields")], False),
            (rows + [rows[0].replace(PKG, PKG.lower())], False),
            (rows + [rows[0].upper()], False), (rows[:2], False), (rows + ["\n"], False)
        ]:
            self.sums.write_text("".join(table))
            self.run(SYNC, *self.args, ok=valid)
            self.run(PUBLISH, *self.args, "--dry-run", ok=valid)
        self.sums.write_text("".join(rows))
        extra = self.out / "extra-1.2.3.spdx.json"
        for mode in ("mismatch", "missing", "symlink", "directory"):
            extra.unlink()
            if mode == "mismatch":
                extra.write_text("wrong content")
            elif mode == "symlink":
                extra.symlink_to(self.out / PKG)
            elif mode == "directory":
                extra.mkdir()
            for command in (SYNC, PUBLISH):
                out = self.run(command, *self.args, ok=False)
                reason = "SHA256SUMS mismatch" if mode == "mismatch" else "Missing or invalid artifact"
                check(reason in out and extra.name in out, out)
            if extra.is_symlink() or extra.is_file():
                extra.unlink()
            elif extra.is_dir():
                extra.rmdir()
            extra.write_text(extra.name)
        out = self.run(PUBLISH, *self.args, MUTATE="sums", ok=False)
        check("SHA256SUMS changed after validation" in out, out)
        print("extra artifact verified, mismatch/missing/symlink/directory and table swap rejected")
        original = self.latest.read_bytes()
        for key, value in [("draft", True), ("build", 99), ("tag_name", "v1"), ("html_url", "https://example.invalid"),
                           ("size", True), ("digest", "sha256:" + "0"*64), ("browser_download_url", "file:///a"),
                           ("fallback_download_urls", []), ("state", "uploading")]:
            data = json.loads(original)
            (data if key in data else data["assets"][0])[key] = value
            self.latest.write_text(json.dumps(data))
            self.run(PUBLISH, *self.args, ok=False)
        self.latest.write_bytes(original)
        for name in (RULE, ZIP, PKG):
            (self.out / name).unlink()
            self.run(SYNC, *self.args, ok=False)
            self.run(PUBLISH, *self.args, ok=False)
            (self.out / name).write_text(name)
        check(not self.events.exists(), "invalid candidate reached R2")

    def livecheck(self):
        self.assets()
        release = json.loads(self.latest.read_bytes())
        pkg = release["assets"][0]
        release["assets"].append({"name": ZIP})

        def expect(reason=""):
            self.latest.write_text(json.dumps(release))
            out = self.run(SYNC, "--check-livecheck", self.latest, ok=not reason)
            check((reason in out) if reason else out.strip() == "1.2.3,4", out)

        expect()
        for field in ("draft", "prerelease"):
            release[field] = True
            expect(field)
            del release[field]
            expect(field)
            release[field] = False
            expect()
        release["assets"].append(pkg)
        expect("got 2")
        release["assets"] = []
        expect("got 0")
        release["assets"] = [pkg]
        release["tag_name"] = "v1.2.4"
        expect("tag mismatch")
        release["tag_name"] = "v1.2.3"
        pkg["state"] = "uploading"
        expect("state")
        pkg["state"] = "uploaded"
        expect()
        digest = pkg.pop("digest")
        expect("digest")
        for bad in [digest.upper(), "sha256:" + "A"*64, "SHA256:" + "a"*64]:
            pkg["digest"] = bad
            expect("digest")
        pkg["digest"] = digest
        pkg["name"] = PKG.upper()
        expect("filename")
        pkg["name"] = PKG
        expect()

    def archive(self):
        self.run(VERIFY)
        self.run(SYNC, *self.args, "--use-mirror", "--manifest-out", self.latest)
        self.run(PUBLISH, *self.args, "--dry-run")
        provenance = json.loads((self.out / "PROVENANCE.json").read_bytes())
        check(len(provenance["artifacts"]) == 5, provenance)
        for artifact in provenance["artifacts"]:
            check(artifact["sha256"] == hashlib.sha256((self.out / artifact["name"]).read_bytes()).hexdigest(), artifact)
        self.run(VERIFY, LEAF=SAMPLES[2][1], ok=False)
        for mutation in ("index", "untracked", "dirty", "head", "snapshot", "snapshot-new", "snapshot-ignored",
                         "snapshot-link", "archive", "status"):
            out = self.run(VERIFY, MUTATE=mutation, ok=False)
            check("release_candidate=" not in out, out)
            if mutation in ("snapshot-new", "snapshot-ignored"):
                name = "Sources/Fixture/New.swift" if mutation == "snapshot-new" else "ignored-input"
                check("Snapshot file list mismatch" in out and name in out, out)
                print("snapshot rejected", name)
            if mutation == "snapshot-link":
                check("Invalid output link: .build" in out, out)
            (self.state / "status-fail").unlink(missing_ok=True)
            self.run("git", "restore", "--staged", "--worktree", ".")
            (self.repo / "changed").unlink(missing_ok=True)

    def mirror(self):
        self.assets()

        def reset(existing=True):
            shutil.rmtree(self.state / "r2", ignore_errors=True)
            self.events.write_text("")
            if existing:
                for path in self.pointers:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text("previous")

        def publish(ok=True, **env):
            out = self.run(PUBLISH, *self.args, ok=ok, **env)
            record = next((line.split(": ", 1)[1] for line in out.splitlines() if line.startswith("Recovery record: ")), None)
            check(record and Path(record).is_file(), out)
            log = Path(record).read_text()
            check(("publish verified" if ok else "publish failed") in log, log)
            return log

        reset()
        publish(False, WRANGLER_VERSION="4.0.0")
        publish()
        check((self.bucket / "download/v1.2.3/SHA256SUMS").read_bytes() == self.sums.read_bytes(),
              "published checksum table differs from validated table")
        events = self.events.read_text().splitlines()
        check(events.count("put") == 6 and events.count("get") == 14 and events.count("cmp") == 10, events)
        self.events.write_text("")
        publish()
        check("put" not in self.events.read_text(), "idempotent write")
        obj = self.bucket / "download/v1.2.3" / PKG
        obj.write_bytes(b"different")
        publish(False)
        check(obj.read_bytes() == b"different", "immutable overwrite")
        for step, op in enumerate(events, 1):
            reset()
            log = publish(False, FAIL_AT=str(step))
            check(self.events.read_text().splitlines()[step-1] == op, (step, op, log))
            check(all(path.read_text() == "previous" for path in self.pointers), (step, log))
            check("restored" in log or "untouched" in log, log)
        last_put = len(events) - events[::-1].index("put")
        for existing in (True, False):
            reset(existing)
            step = last_put if existing else last_put - 4
            out = self.run(PUBLISH, *self.args, ok=False, FAIL_AT=str(step), LOG_FAILURE="1")
            check("publish failed: CalledProcessError" in out and "status.log failed" in out, out)
            for path in self.pointers:
                key = "releases/" + str(path.relative_to(self.bucket))
                check(f"recovery {key} restored" in out, out)
                check(path.read_text() == "previous" if existing else not path.exists(), out)
            print("status.log failure confirmed both", "restores" if existing else "deletions")
        reset()
        log = publish(False, FAIL_AT=str(last_put), CONFLICT="1")
        check("conflict-preserved" in log and self.pointers[1].read_text().strip() == "foreign", log)
        reset()
        log = publish(False, FAIL_AT=str(len(events)), FAIL_CODE="1")
        check(log.count("restored") == 2, log)
        for second in [1, 4, 5, 6]:
            reset()
            log = publish(False, FAIL_AT=str(last_put), FAIL_AGAIN=str(last_put + second))
            check("unconfirmed" in log and "restored" in log, log)
        reset(False)
        publish(False, FAIL_AT=str(last_put - 4))
        check(not any(path.exists() for path in self.pointers), "first publish failed to roll back")
        print("faults", len(events), events)

    def codesign_requirement(self):
        log = self.state / "codesign-test-requirements"
        log.unlink(missing_ok=True)
        self.run(BUILD)
        build_reqs = log.read_text().splitlines() if log.exists() else []
        check(len(build_reqs) >= 1, f"build-installer.sh did not pass --test-requirement: {build_reqs}")
        for req in build_reqs:
            check(req.startswith("=") and not req.startswith("=="), f"unexpected inline requirement prefix: {req}")
            check('certificate leaf[subject.OU] = "NC33STD88A"' in req
                  and "certificate leaf[field.1.2.840.113635.100.6.1.13]" in req, req)
        log.unlink(missing_ok=True)
        self.run(VERIFY)
        verify_reqs = log.read_text().splitlines() if log.exists() else []
        check(len(verify_reqs) >= 2, f"verify-release-candidate.sh did not pass --test-requirement: {verify_reqs}")
        for req in verify_reqs:
            check(req.startswith("=") and not req.startswith("=="), f"unexpected inline requirement prefix: {req}")
            check('certificate leaf[subject.OU] = "NC33STD88A"' in req
                  and "certificate leaf[field.1.2.840.113635.100.6.1.13]" in req, req)
        missing_prefix = self.run("codesign", "--verify", "--test-requirement", "anchor apple generic", "app", ok=False)
        check("invalid requirement specification" in missing_prefix, missing_prefix)
        double_prefix = self.run("codesign", "--verify", "--test-requirement", "==anchor apple generic", "app", ok=False)
        check("invalid requirement specification" in double_prefix, double_prefix)
        self.run("codesign", "--verify", "--test-requirement", "=anchor apple generic", "app", ok=True)

    def metallib(self):
        # Baseline valid macOS 14.0 metallib passes both build-installer.sh and verify-release-candidate.sh.
        self.run(BUILD)
        self.run(VERIFY)
        # Missing compiled metallib in app bundle must fail hard.
        out = self.run(BUILD, SKIP_METALLIB="1", ok=False)
        check("CNShaders.metallib" in out, out)
        out = self.run(VERIFY, SKIP_METALLIB="1", ok=False)
        check("CNShaders.metallib" in out, out)
        # Wrong deployment target (PlatformMajor != 14) or corrupt metallib must fail hard.
        for bad in ("target", "corrupt"):
            out = self.run(BUILD, BAD_METALLIB=bad, ok=False)
            check("PlatformMajor" in out or "头信息" in out or "Metal" in out, out)
            out = self.run(VERIFY, BAD_METALLIB=bad, ok=False)
            check("PlatformMajor" in out or "CNShaders.metallib" in out, out)
        # Expanded .pkg Payload missing or tampered metallib must fail hard.
        out = self.run(BUILD, DROP_PKG_METALLIB="1", ok=False)
        check("CNShaders.metallib" in out, out)
        out = self.run(VERIFY, DROP_PKG_METALLIB="1", ok=False)
        check("CNShaders.metallib" in out, out)
        for tamper in ("target", "corrupt"):
            out = self.run(BUILD, TAMPER_PKG_METALLIB=tamper, ok=False)
            check("PlatformMajor" in out or "头信息" in out or "Metal" in out, out)
            out = self.run(VERIFY, TAMPER_PKG_METALLIB=tamper, ok=False)
            check("PlatformMajor" in out or "CNShaders.metallib" in out, out)
        # CleanNestMCP Identifier symmetry across .app and expanded .pkg payload must fail closed.
        out = self.run(VERIFY, BAD_MCP_IDENTIFIER="1", ok=False)
        check("Identifier must equal com.zone.cleannest.mcp" in out, out)
        out = self.run(VERIFY, DROP_PKG_MCP="1", ok=False)
        check("missing CleanNestMCP executable" in out, out)
        out = self.run(VERIFY, TAMPER_PKG_MCP_ID="1", ok=False)
        check("Identifier must equal com.zone.cleannest.mcp" in out, out)


if __name__ == "__main__":
    for test in sys.argv[1:] or ["gates", "livecheck", "archive", "mirror", "codesign_requirement", "metallib"]:
        with tempfile.TemporaryDirectory() as directory:
            getattr(Fixture(Path(directory).resolve()), test)()
        print(test, "OK", flush=True)
