"""One `hermes-review --watch` per repo (bead s89).

Mirrors the lock in bin/hermes-run: an atomic mkdir under the repo's log dir with a pid
file inside (macOS has no flock). A lock whose pid is gone is stale and is replaced.
"""

from __future__ import annotations

import os
import shutil
from collections.abc import Iterator, Mapping
from contextlib import contextmanager
from pathlib import Path

LOCK_NAME = ".review-watch.lock"
BUSY_EXIT = 3  # same as hermes-run's "already running"


class WatcherRunning(Exception):
    def __init__(self, pid: int) -> None:
        super().__init__(
            f"hermes-review --watch is already running (pid {pid}). "
            "Refusing to start a second watcher."
        )
        self.pid = pid


def log_dir_for(repo: Path, env: Mapping[str, str]) -> Path:
    """The log dir hermes-run uses: HERMES_LOG_DIR, else <repo>/logs."""
    return Path(env.get("HERMES_LOG_DIR") or repo / "logs")


# Accepted risks, as in bin/hermes-run: a pid reused by an unrelated process makes a dead
# watcher's lock look alive (remove the lock dir by hand); a starter that arrives between
# mkdir and the pid write sees no pid, treats the lock as stale and both run (a window of
# microseconds, and the cost is only a duplicate review pass).
def _alive_pid(lock: Path) -> int | None:
    try:
        pid = int((lock / "pid").read_text().strip())
        if pid <= 0:
            return None
        os.kill(pid, 0)
    except (OSError, ValueError):  # no pid file, junk pid, or no such process
        return None
    return pid


@contextmanager
def watcher_lock(log_dir: Path) -> Iterator[None]:
    """Hold the watcher lock, or raise WatcherRunning if a live watcher has it."""
    log_dir.mkdir(parents=True, exist_ok=True)
    lock = log_dir / LOCK_NAME
    try:
        lock.mkdir()
    except FileExistsError:
        pid = _alive_pid(lock)
        if pid is not None:
            raise WatcherRunning(pid) from None
        shutil.rmtree(lock, ignore_errors=True)
        try:
            lock.mkdir()
        except FileExistsError:  # another watcher won the race for the stale lock
            raise WatcherRunning(_alive_pid(lock) or 0) from None
    (lock / "pid").write_text(f"{os.getpid()}\n")
    try:
        yield
    finally:
        shutil.rmtree(lock, ignore_errors=True)
