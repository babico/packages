#!/usr/bin/env python3
"""Backfill tracked/chatgpt.json with every version still hosted upstream.

OpenAI's Linux APT pool keeps version-pinned .deb files at

    https://persistent.oaistatic.com/codex-app-prod/linux/deb/pool/main/c/chatgpt/chatgpt_<version>_<arch>.deb

even though the repository index only advertises the current release. Candidate
versions are collected from public downstream packaging histories (Gentoo
overlay, Pacstall, numtide/llm-agents.nix, nixpkgs), then probed against the
upstream pool. Version-pinned macOS zips are probed as well and included when
available.
"""
import concurrent.futures
import datetime as dt
import email.utils
import json
import os
import pathlib
import re
import subprocess
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
TRACK = ROOT / "tracked" / "chatgpt.json"
POOL_BASE = "https://persistent.oaistatic.com/codex-app-prod/linux/deb/pool/main/c/chatgpt"
MAC_BASE = "https://persistent.oaistatic.com/codex-app-prod"
UA = "packages-backfill"

SOURCES = [
    ("gentoo-zh/overlay", "app-misc/chatgpt-desktop"),
    ("pacstall/pacstall-programs", "packages/chatgpt-deb"),
    ("numtide/llm-agents.nix", "packages/chatgpt"),
    ("NixOS/nixpkgs", "pkgs/by-name/ch/chatgpt/source.json"),
]
VERSION_RE = re.compile(r"26\.\d+\.\d+")


def gh_token():
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if token:
        return token
    try:
        return subprocess.check_output(["gh", "auth", "token"], text=True).strip()
    except Exception:
        return ""


def gh_commits(repo, path, token):
    headers = {"Accept": "application/vnd.github+json", "User-Agent": UA}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    page = 1
    while page <= 10:
        url = (
            f"https://api.github.com/repos/{repo}/commits?path={path}"
            f"&per_page=100&page={page}"
        )
        req = urllib.request.Request(url, headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = json.load(resp)
        except Exception as exc:
            print(f"  [warn] {repo}/{path} page {page}: {exc}", flush=True)
            break
        if not data:
            break
        for c in data:
            msg = (c.get("commit") or {}).get("message", "")
            for v in VERSION_RE.findall(msg):
                yield v
        if len(data) < 100:
            break
        page += 1


def head(url):
    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": UA})
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return {
                "ok": resp.status == 200,
                "url": resp.geturl(),
                "size": int(resp.headers.get("Content-Length") or 0),
                "last_modified": resp.headers.get("Last-Modified", ""),
            }
    except urllib.error.HTTPError as exc:
        return {"ok": False, "status": exc.code}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def iso_date(http_date):
    if not http_date:
        return ""
    try:
        return (
            email.utils.parsedate_to_datetime(http_date)
            .astimezone(dt.timezone.utc)
            .replace(microsecond=0)
            .isoformat()
            .replace("+00:00", "Z")
        )
    except Exception:
        return ""


def sort_key(entry):
    v = entry.get("version", "")
    parts = [int(p) if p.isdigit() else 0 for p in v.replace("-", ".").split(".")]
    return (parts, v)


def main():
    existing = json.loads(TRACK.read_text()) if TRACK.exists() else []
    existing_by_version = {e["version"]: e for e in existing}
    token = gh_token()
    versions = set(existing_by_version)
    # Known versions observed in OpenAI's install-arch.sh fallback list that
    # downstream packagers skipped over.
    versions.update({"26.1212.41730", "26.1215.22330"})
    for repo, path in SOURCES:
        found = set(gh_commits(repo, path, token))
        print(f"[chatgpt] {repo}: {len(found)} version(s)", flush=True)
        versions.update(found)
    print(f"[chatgpt] candidate versions: {len(versions)}", flush=True)

    tasks = []
    for v in sorted(versions):
        for arch in ("amd64", "arm64"):
            tasks.append((v, "linux", arch, f"{POOL_BASE}/chatgpt_{v}_{arch}.deb"))
        for arch in ("arm64", "x64"):
            tasks.append((v, "macos", arch, f"{MAC_BASE}/ChatGPT-darwin-{arch}-{v}.zip"))

    results = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as ex:
        futs = {ex.submit(head, url): (v, os_name, cpu, url) for v, os_name, cpu, url in tasks}
        for fut in concurrent.futures.as_completed(futs):
            v, os_name, cpu, url = futs[fut]
            try:
                r = fut.result()
            except Exception:
                continue
            if r.get("ok"):
                results[(v, os_name, cpu)] = r
    linux_versions = sorted({v for (v, os_name, _cpu), r in results.items() if os_name == "linux"})
    print(f"[chatgpt] upstream-available versions: {len(linux_versions)}", flush=True)

    now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    entries = []
    added = 0
    for v in linux_versions:
        if v in existing_by_version:
            entries.append(existing_by_version[v])
            continue
        assets = []
        dates = []
        for cpu in ("amd64", "arm64"):
            r = results.get((v, "linux", cpu))
            if not r:
                continue
            url = f"{POOL_BASE}/chatgpt_{v}_{cpu}.deb"
            assets.append(
                {
                    "os": "linux",
                    "cpu": cpu,
                    "url": url,
                    "name": f"chatgpt_{v}_{cpu}.deb",
                }
            )
            if r.get("last_modified"):
                dates.append(r["last_modified"])
        for cpu in ("arm64", "x64"):
            r = results.get((v, "macos", cpu))
            if not r:
                continue
            url = f"{MAC_BASE}/ChatGPT-darwin-{cpu}-{v}.zip"
            assets.append(
                {
                    "os": "macos",
                    "cpu": cpu,
                    "url": url,
                    "name": f"ChatGPT-darwin-{cpu}-{v}.zip",
                }
            )
            if r.get("last_modified"):
                dates.append(r["last_modified"])
        if not any(a["os"] == "linux" for a in assets):
            continue
        # Earliest Last-Modified across architectures approximates the release date.
        released = ""
        if dates:
            parsed = [email.utils.parsedate_to_datetime(d) for d in dates]
            parsed = [d.astimezone(dt.timezone.utc) for d in parsed if d]
            if parsed:
                released = (
                    min(parsed).replace(microsecond=0).isoformat().replace("+00:00", "Z")
                )
        entries.append(
            {
                "version": v,
                "released_at": released,
                "added_at": now,
                "archs": ["amd64", "arm64"],
                "assets": assets,
            }
        )
        added += 1

    entries.sort(key=sort_key, reverse=True)
    TRACK.write_text(json.dumps(entries, indent=2) + "\n")
    print(f"[chatgpt] wrote {len(entries)} entries (+{added})", flush=True)


if __name__ == "__main__":
    main()
