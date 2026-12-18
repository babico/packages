#!/usr/bin/env python3
"""Shared Hugging Face commit rate limiter for the backfill scripts.

Hugging Face allows 128 repository commits per hour. Keep a shared reservation
journal on disk (flock-protected) so every backfill worker stays within 127
commits per wall-clock hour. When the hour's budget is exhausted—or when the
API still returns 429—sleep until the next clock-hour boundary so the next
batch starts at the beginning of a fresh hour.
"""
import contextlib
import datetime as dt
import fcntl
import json
import os
import pathlib
import time
import uuid

MAX_COMMITS_PER_HOUR = int(os.environ.get("HF_MAX_COMMITS_PER_HOUR", "127"))
STATE_PATH = pathlib.Path(
    os.environ.get(
        "HF_RATE_STATE",
        os.path.join(os.path.expanduser("~"), ".cache", "opencode", "tmp", "hf-commit-rate.json"),
    )
)
BOUNDARY_PAD_SECONDS = float(os.environ.get("HF_RATE_BOUNDARY_PAD", "2"))


def is_rate_limit(exc):
    text = str(exc).lower()
    return "429" in text or "rate limit" in text


def _hour_bounds(now):
    start = int(now // 3600) * 3600
    return start, start + 3600


def _fmt_utc(ts):
    return dt.datetime.fromtimestamp(ts, dt.timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC")


def next_hour_wait(now=None):
    now = time.time() if now is None else now
    _start, end = _hour_bounds(now)
    return max(0.0, end - now) + BOUNDARY_PAD_SECONDS


def sleep_until_next_hour(reason="rate limit"):
    wait = next_hour_wait()
    target = time.time() + wait
    print(
        f"    [rate-limit] {reason}; sleeping {wait:.0f}s until hourly boundary "
        f"{_fmt_utc(target)}",
        flush=True,
    )
    time.sleep(wait)


def retry_sleep(exc, attempt):
    if is_rate_limit(exc):
        sleep_until_next_hour("HTTP 429 / commit rate limit")
        return
    time.sleep(min(60, 2 * (attempt + 1)))


class CommitRateLimiter:
    def __init__(self, limit=None, state_path=None):
        self.limit = int(limit if limit is not None else MAX_COMMITS_PER_HOUR)
        self.state_path = pathlib.Path(state_path) if state_path is not None else STATE_PATH
        self.lock_path = self.state_path.with_name(self.state_path.name + ".lock")

    @contextlib.contextmanager
    def _locked(self):
        self.state_path.parent.mkdir(parents=True, exist_ok=True)
        with open(self.lock_path, "a+") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            try:
                yield
            finally:
                fcntl.flock(lock, fcntl.LOCK_UN)

    def _read(self):
        try:
            data = json.loads(self.state_path.read_text())
        except Exception:
            return []
        if isinstance(data, dict):
            data = data.get("commits", [])
        if not isinstance(data, list):
            return []
        out = []
        for item in data:
            if isinstance(item, dict) and item.get("id") and isinstance(item.get("ts"), (int, float)):
                out.append(item)
        return out

    def _write(self, entries):
        self.state_path.write_text(json.dumps({"commits": entries}))

    def acquire(self):
        """Reserve one commit slot, sleeping until the next hour boundary if full."""
        while True:
            now = time.time()
            start, end = _hour_bounds(now)
            with self._locked():
                entries = [e for e in self._read() if e["ts"] >= start]
                if len(entries) < self.limit:
                    token = uuid.uuid4().hex
                    entries.append({"id": token, "ts": now})
                    self._write(entries)
                    return token
                used = len(entries)
            wait = max(0.0, end - now) + BOUNDARY_PAD_SECONDS
            target = now + wait
            print(
                f"    [hf-rate] hourly commit budget reached ({used}/{self.limit}); "
                f"sleeping {wait:.0f}s until next hour boundary {_fmt_utc(target)}",
                flush=True,
            )
            time.sleep(wait)

    def release(self, token):
        """Drop an unused reservation after a failed commit attempt."""
        with self._locked():
            entries = [e for e in self._read() if e.get("id") != token]
            self._write(entries)


LIMITER = CommitRateLimiter()


def commit_with_limit(api, make_operations, *, repo_id, repo_type, commit_message, max_attempts=8):
    """Create one commit under the shared hourly budget with rate-limit retries."""
    attempt = 0
    while True:
        token = LIMITER.acquire()
        try:
            api.create_commit(
                repo_id=repo_id,
                repo_type=repo_type,
                operations=make_operations(),
                commit_message=commit_message,
            )
            return
        except Exception as exc:
            LIMITER.release(token)
            if is_rate_limit(exc):
                retry_sleep(exc, attempt)
                continue
            attempt += 1
            if attempt >= max_attempts:
                raise
            retry_sleep(exc, attempt)
