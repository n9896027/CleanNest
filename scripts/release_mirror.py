"""R2 publication for a validated private working copy, with conditional recovery.

Serialize publishers externally. Wrangler CLI offers no atomic multi-key transaction
or compare-and-swap between our last observation and a write.
"""
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile

WRANGLER = ["npx", "--no-install", "wrangler"]
PIN = "4.50.0"
IMMUTABLE = "public, max-age=31536000, immutable"


class Publisher:
    def __init__(self, bucket, work, candidate):
        self.bucket = bucket
        self.work = work
        self.recovery = Path(tempfile.mkdtemp(prefix="mirror-recovery-", dir=candidate))
        self.log = self.recovery / "status.log"
        print(f"Recovery record: {self.log}", flush=True)

    def record(self, event):
        print(event, flush=True)
        with self.log.open("a", encoding="utf-8") as out:
            print(event, file=out)

    def command(self, action, key, *args):
        return WRANGLER + ["r2", "object", action, f"{self.bucket}/{key}", "--remote", *args]

    def get(self, key, dest):
        dest.unlink(missing_ok=True)
        result = subprocess.run(self.command("get", key, "--file", str(dest)),
                                capture_output=True, text=True)
        if result.returncode:
            # Never infer nonexistence from a generic 404, auth failure or timeout.
            if result.stderr.strip() in ("NoSuchKey", "The specified key does not exist."):
                return None
            raise RuntimeError(f"R2 get failed: {key}")
        if not dest.is_file():
            raise RuntimeError(f"No R2 readback: {key}")
        return dest

    @staticmethod
    def same(a, b):
        if a is None or b is None:
            return a is b
        code = subprocess.run(["cmp", "-s", str(a), str(b)]).returncode
        if code not in (0, 1):
            raise RuntimeError("cmp failed")
        return code == 0

    def put(self, key, src, cache, mime):
        subprocess.run(self.command("put", key, "--file", str(src),
                                    "--cache-control", cache, "--content-type", mime), check=True)
        if not self.same(src, self.get(key, self.work / "readback")):
            raise RuntimeError(f"R2 readback mismatch: {key}")

    def recover(self, key, src, cache, mime, old):
        current = self.get(key, self.work / "current")
        if self.same(old, current):
            return "unchanged"
        if not self.same(src, current):
            return "conflict-preserved"
        if old is None:
            subprocess.run(self.command("delete", key), check=True)
            if self.get(key, self.work / "readback") is not None:
                raise RuntimeError("Rollback deletion unconfirmed")
        else:
            self.put(key, old, cache, mime)
        return "restored"

    def publish(self, immutable, pointers):
        attempted = []
        try:
            version = subprocess.check_output(WRANGLER + ["--version"], text=True).strip()
            if version != PIN:
                raise RuntimeError(f"Requires Wrangler {PIN}")
            missing = []
            for item in immutable:
                key, src, *_ = item
                previous = self.get(key, self.work / "probe")
                if previous is None:
                    missing.append(item)
                elif not self.same(src, previous):
                    raise RuntimeError(f"Refusing immutable overwrite: {key}")
            for item in missing:
                self.put(*item)
            backups = {}
            for key, *_ in pointers:
                backups[key] = self.get(key, self.recovery / Path(key).name)
                self.record(f"backup {key} {'present' if backups[key] else 'absent'}")
            for item in pointers:
                key, src, *_ = item
                current = self.get(key, self.work / "current")
                if not self.same(backups[key], current):
                    raise RuntimeError(f"Concurrent change: {key}")
                if self.same(src, current):
                    continue
                attempted.append(item)
                self.put(*item)
            self.record("publish verified")
        except (Exception, KeyboardInterrupt) as original:
            summary = []

            def report(event):
                summary.append(event)
                try:
                    self.record(event)
                except (Exception, KeyboardInterrupt) as error:
                    summary.append(f"status.log failed: {error!r}")

            report(f"publish failed: {original!r}")
            if not attempted:
                report("mutable objects untouched")
            for item in reversed(attempted):
                try:
                    state = self.recover(*item, backups[item[0]])
                except (Exception, KeyboardInterrupt) as error:
                    state = f"unconfirmed: {error}"
                report(f"recovery {item[0]} {state}")
            raise RuntimeError("\n".join(summary)) from original


def main():
    bucket, version, pkg, archive, work, candidate, dry_run, pin = sys.argv[1:]
    work = Path(work)
    prefix = f"releases/download/v{version}"
    rules = "CleanNestAgentRules.zip"
    artifacts = work / "artifacts"
    checksums = runpy.run_path(str(Path(__file__).with_name("release_checks.py")))["checksums"]
    checksums(artifacts / "SHA256SUMS", [pkg, archive, rules], expected=pin)
    immutable = [(f"{prefix}/{name}", artifacts / name, IMMUTABLE, mime) for name, mime in (
        (pkg, "application/x-newton-compatible-pkg"), (archive, "application/zip"),
        (rules, "application/zip"), ("SHA256SUMS", "text/plain; charset=utf-8"))]
    pointers = [
        (f"releases/latest/download/{rules}", artifacts / rules,
         "public, max-age=300, must-revalidate", "application/zip"),
        ("releases/latest.json", work / "latest.json",
         "public, max-age=60, must-revalidate", "application/json; charset=utf-8")]
    if dry_run == "1":
        for key, *_ in immutable + pointers:
            print("[dry-run]", bucket, key)
        return
    Publisher(bucket, work, candidate).publish(immutable, pointers)


if __name__ == "__main__":
    main()
