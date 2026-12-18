#!/usr/bin/env python3
"""Build & upload historical hf-cli .debs from PyPI releases (batched)."""
import concurrent.futures
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time

from huggingface_hub import CommitOperationAdd, HfApi

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = "hf-cli"
LETTER = "h"
HF_REPO = os.environ.get("HF_REPO", "babico/packages")
HF_REPO_TYPE = os.environ.get("HF_REPO_TYPE", "dataset")
WORKERS = int(os.environ.get("WORKERS", "2"))
BATCH_FILES = int(os.environ.get("BATCH_FILES", "100"))
SLEEP_429 = float(os.environ.get("SLEEP_429", "900"))
TEMPLATE = ROOT / ".github" / "build" / APP / "control.tmpl"
UV = shutil.which("uv") or os.path.expanduser("~/.local/bin/uv")


def render_control(version, arch):
    cfg = {}
    for line in (ROOT / ".github" / "build" / APP / "config.yml").read_text().splitlines():
        if ":" in line and not line.strip().startswith("#"):
            k, v = line.split(":", 1)
            cfg[k.strip()] = v.strip().strip("\"'")
    text = TEMPLATE.read_text()
    values = {
        "${PACKAGE}": cfg.get("name", APP),
        "${VERSION}": version,
        "${ARCH}": arch,
        "${MAINTAINER}": cfg.get("maintainer", "Personal Packages <hello@babico.name.tr>"),
        "${HOMEPAGE}": cfg.get("homepage", ""),
        "${DESCRIPTION}": cfg.get("description", ""),
    }
    for k, v in values.items():
        text = text.replace(k, v)
    return text


def is_rate_limit(exc):
    text = str(exc).lower()
    return "429" in text or "rate limit" in text


def retry_sleep(exc, attempt):
    if is_rate_limit(exc):
        print(f"    [rate-limit] sleeping {SLEEP_429:.0f}s before retry", flush=True)
        time.sleep(SLEEP_429)
        return
    time.sleep(min(60, 2 * (attempt + 1)))


def commit_batch(api, batch):
    attempt = 0
    while True:
        ops = [CommitOperationAdd(path_in_repo=p, path_or_fileobj=local) for p, local in batch]
        try:
            api.create_commit(
                repo_id=HF_REPO,
                repo_type=HF_REPO_TYPE,
                operations=ops,
                commit_message=f"chore: backfill {len(ops)} hf-cli deb(s)",
            )
            return
        except Exception as exc:
            if is_rate_limit(exc):
                retry_sleep(exc, attempt)
                continue
            attempt += 1
            if attempt >= 8:
                raise
            retry_sleep(exc, attempt)


def build_one(task, outdir):
    version, arch, platform, hf_path = task
    tmp = tempfile.mkdtemp(prefix="hf-cli-build-", dir=outdir)
    try:
        root = os.path.join(tmp, "debroot")
        site = os.path.join(root, "opt", "hf-cli", "site-packages")
        os.makedirs(site)
        os.makedirs(os.path.join(root, "DEBIAN"))
        os.makedirs(os.path.join(root, "usr", "bin"))
        env = os.environ.copy()
        env.setdefault("TMPDIR", "/home/babico/.cache/opencode/tmp")
        subprocess.run(
            [UV, "pip", "install", "--quiet", "--target", site,
             "--python-platform", platform, "--python-version", "3.12",
             "--only-binary", ":all:", f"huggingface_hub=={version}"],
            check=True, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
        )
        for p in pathlib.Path(site).rglob("*.so"):
            if "hf_xet" not in p.parts:
                p.unlink()
        wrapper = """#!/usr/bin/python3
import sys
sys.path.insert(0, "/opt/hf-cli/site-packages")
try:
    from huggingface_hub.cli.hf import main
except ImportError:
    try:
        from huggingface_hub.commands.huggingface_cli import main
    except ImportError:
        from huggingface_hub.cli.huggingface_cli import main
if __name__ == "__main__":
    sys.exit(main())
"""
        hfbin = os.path.join(root, "usr", "bin", "hf")
        pathlib.Path(hfbin).write_text(wrapper)
        os.chmod(hfbin, 0o755)
        os.symlink("hf", os.path.join(root, "usr", "bin", "huggingface-cli"))
        (pathlib.Path(root) / "DEBIAN" / "control").write_text(render_control(version, arch))
        out = os.path.join(tmp, "out.deb")
        subprocess.run(
            ["dpkg-deb", "--build", "--root-owner-group", "-Zxz", "-z1", root, out],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
        )
        dest = os.path.join(outdir, f"{version}_{arch}.deb")
        os.replace(out, dest)
        return version, arch, os.path.getsize(dest), dest
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main():
    tracked = json.loads((ROOT / "tracked" / f"{APP}.json").read_text())
    api = HfApi()
    have = {s.rfilename for s in api.dataset_info(HF_REPO).siblings}
    platforms = {"amd64": "x86_64-manylinux_2_28", "arm64": "aarch64-manylinux_2_28"}
    tasks = []
    for entry in tracked:
        v = entry["version"]
        for arch, platform in platforms.items():
            hf_path = f"pool/main/{LETTER}/{APP}/{APP}_{v}_{arch}.deb"
            if hf_path in have:
                continue
            tasks.append((v, arch, platform, hf_path))
    print(f"[{APP}] missing builds: {len(tasks)}", flush=True)
    done = 0
    failed = []
    for start in range(0, len(tasks), BATCH_FILES):
        chunk = tasks[start:start + BATCH_FILES]
        batch_dir = tempfile.mkdtemp(prefix="hf-batch-", dir="/home/babico/.cache/opencode/tmp")
        built = []
        try:
            with concurrent.futures.ThreadPoolExecutor(max_workers=min(WORKERS, len(chunk))) as ex:
                futs = {ex.submit(build_one, t, batch_dir): t for t in chunk}
                for fut in concurrent.futures.as_completed(futs):
                    t = futs[fut]
                    try:
                        v, arch, size, local = fut.result()
                        built.append((t[3], local, v, arch, size))
                    except Exception as exc:
                        failed.append((t, str(exc)))
                        print(f"[{APP}] FAIL {t[0]} {t[1]}: {exc}", flush=True)
            if built:
                commit_batch(api, [(hf_path, local) for hf_path, local, *_ in built])
                done += len(built)
                last = built[-1]
                print(f"[{APP}] uploaded {last[2]} {last[3]} ({last[4]//1024//1024} MB) [{done}/{len(tasks)}]", flush=True)
        finally:
            shutil.rmtree(batch_dir, ignore_errors=True)
    print(f"[{APP}] DONE uploaded={done} failed={len(failed)}", flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
