#!/usr/bin/env python3
"""Backfill tracked upstream .deb assets for one app into the HF pool.

Downloads each missing upstream .deb into a per-batch temp dir and commits a
batch to the Hugging Face dataset repo as pool/main/<letter>/<app>/<pool_name>.
Batches are large so we stay well under HF's 128 commits/hour limit.
"""
import concurrent.futures
import json
import os
import pathlib
import shutil
import sys
import tempfile
import time
import urllib.request

from huggingface_hub import CommitOperationAdd, HfApi

ROOT = pathlib.Path(__file__).resolve().parent.parent
BUILD_DIR = ROOT / ".github" / "build"
TRACK_DIR = ROOT / "tracked"
HF_REPO = os.environ.get("HF_REPO", "babico/packages")
HF_REPO_TYPE = os.environ.get("HF_REPO_TYPE", "dataset")
BATCH_FILES = int(os.environ.get("BATCH_FILES", "20"))
DL_WORKERS = int(os.environ.get("DL_WORKERS", "4"))
SLEEP_429 = float(os.environ.get("SLEEP_429", "600"))


def yget(path, key):
    text = pathlib.Path(path).read_text()
    for line in text.splitlines():
        s = line.strip()
        if not s or s.startswith("#") or s.startswith("-") or ":" not in s:
            continue
        k, v = s.split(":", 1)
        if k.strip() != key:
            continue
        v = v.strip()
        if "#" in v and v[0] not in "\"'":
            v = v.split("#", 1)[0].strip()
        if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
            v = v[1:-1]
        return v
    return ""


def product_dir(app):
    return "mattermost" if app == "mattermost-desktop" else app


def is_rate_limit(exc):
    text = str(exc).lower()
    return "429" in text or "rate limit" in text


def retry_sleep(exc, attempt):
    if is_rate_limit(exc):
        print(f"    [rate-limit] sleeping {SLEEP_429:.0f}s before retry", flush=True)
        time.sleep(SLEEP_429)
        return
    time.sleep(min(60, 2 * (attempt + 1)))


def fetch_to_file(url, dest):
    for attempt in range(5):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "packages-backfill"})
            with urllib.request.urlopen(req, timeout=300) as r, open(dest, "wb") as f:
                while True:
                    chunk = r.read(1024 * 1024)
                    if not chunk:
                        break
                    f.write(chunk)
            with open(dest, "rb") as f:
                if not f.read(8).startswith(b"!<arch>\n"):
                    raise RuntimeError(f"not a deb archive: {url}")
            return dest
        except Exception:
            if attempt == 4:
                raise
            time.sleep(2 * (attempt + 1))
    raise RuntimeError(f"failed: {url}")


def commit_batch(api, batch):
    attempt = 0
    while True:
        ops = [
            CommitOperationAdd(path_in_repo=path, path_or_fileobj=local_path)
            for path, local_path in batch
        ]
        try:
            api.create_commit(
                repo_id=HF_REPO,
                repo_type=HF_REPO_TYPE,
                operations=ops,
                commit_message=f"chore: backfill {len(ops)} deb(s)",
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


def main():
    if len(sys.argv) < 2:
        print("usage: hf-backfill-app.py <app> [--dry-run] [--versions v1,v2]", file=sys.stderr)
        return 2
    app = sys.argv[1]
    dry = "--dry-run" in sys.argv
    only_versions = None
    if "--versions" in sys.argv:
        only_versions = set(sys.argv[sys.argv.index("--versions") + 1].split(","))
    pdir = product_dir(app)
    cfg_dir = BUILD_DIR / pdir
    pool_letter = yget(cfg_dir / "config.yml", "pool_letter")
    tracked = json.loads((TRACK_DIR / f"{app}.json").read_text())
    if only_versions is not None:
        tracked = [e for e in tracked if e["version"] in only_versions]

    targets = {}
    for bf in sorted(cfg_dir.glob("deb-*.yml")):
        arch = yget(bf, "arch")
        suffix = yget(bf, "suffix")
        dl = yget(bf, "download_url")
        pool = yget(bf, "pool_name") or yget(bf, "inner_pattern")
        if not arch or not dl or not pool or "${VERSION}" not in dl or not dl.startswith("http"):
            continue
        targets[arch] = (suffix, dl, pool)
    print(f"[{app}] config targets: {', '.join(sorted(targets))}", flush=True)

    api = HfApi()
    have = {s.rfilename for s in api.dataset_info(HF_REPO).siblings}
    by_version = {v["version"]: v for v in tracked}
    planned = []
    missing = []
    for version in [v["version"] for v in tracked]:
        for arch, (suffix, dl_tpl, pool_tpl) in targets.items():
            url = dl_tpl.replace("${VERSION}", version).replace("${SUFFIX}", suffix)
            pool_name = pool_tpl.replace("${VERSION}", version)
            path = f"pool/main/{pool_letter}/{app}/{pool_name}"
            if path in have:
                continue
            entry = by_version.get(version)
            want_name = url.rsplit("/", 1)[-1]
            match = next(
                (a for a in (entry or {}).get("assets", [])
                 if a.get("url") == url or a.get("name") == want_name),
                None,
            )
            if match:
                planned.append((path, match["url"]))
            elif entry is not None and not entry.get("assets"):
                planned.append((path, url))
            else:
                missing.append((version, arch))
    print(f"[{app}] tracked={len(tracked)} missing-on-hf={len(planned)} no-upstream={len(missing)}", flush=True)
    if dry:
        for p, u in planned[:20]:
            print(" PLAN", p, "<-", u)
        return 0

    done = 0
    failed = []
    for start in range(0, len(planned), BATCH_FILES):
        chunk = planned[start:start + BATCH_FILES]
        batch_dir = tempfile.mkdtemp(prefix="hf-batch-", dir="/home/babico/.cache/opencode/tmp")
        batch = []
        try:
            with concurrent.futures.ThreadPoolExecutor(max_workers=min(DL_WORKERS, len(chunk))) as ex:
                futs = {
                    ex.submit(fetch_to_file, url, os.path.join(batch_dir, f"{i}.deb")): (path, url)
                    for i, (path, url) in enumerate(chunk)
                }
                for fut in concurrent.futures.as_completed(futs):
                    path, url = futs[fut]
                    try:
                        local = fut.result()
                        batch.append((path, local))
                    except Exception as exc:
                        failed.append((path, url, str(exc)))
                        print(f"[{app}] FAIL {path}: {exc}", flush=True)
            if batch:
                attempt = 0
                while True:
                    try:
                        commit_batch(api, batch)
                        break
                    except Exception as exc:
                        attempt += 1
                        if attempt >= 5:
                            raise
                        retry_sleep(exc, attempt)
                done += len(batch)
                print(f"[{app}] uploaded {done}/{len(planned)} ({batch[-1][0]})", flush=True)
        finally:
            shutil.rmtree(batch_dir, ignore_errors=True)
    print(f"[{app}] DONE uploaded={done} failed={len(failed)}", flush=True)
    for f in failed[:20]:
        print("  FAILED", *f, flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
