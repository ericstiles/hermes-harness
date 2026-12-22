"""hermes-review --watch: one watcher per repo (bead s89)."""

from __future__ import annotations

import os
from pathlib import Path

import pytest

from pr_review.instance_lock import LOCK_NAME, WatcherRunning, watcher_lock


def test_second_watcher_refused(tmp_path: Path) -> None:
    with watcher_lock(tmp_path):
        with pytest.raises(WatcherRunning) as err, watcher_lock(tmp_path):
            pass
        assert err.value.pid == os.getpid()
        assert f"pid {os.getpid()}" in str(err.value)


def test_stale_lock_replaced(tmp_path: Path) -> None:
    lock = tmp_path / LOCK_NAME
    lock.mkdir()
    (lock / "pid").write_text("2147483646\n")  # no such process
    with watcher_lock(tmp_path):
        assert (lock / "pid").read_text().strip() == str(os.getpid())


def test_unreadable_pid_is_stale(tmp_path: Path) -> None:
    (tmp_path / LOCK_NAME).mkdir()  # no pid file
    with watcher_lock(tmp_path):
        pass


def test_lock_removed_on_exit(tmp_path: Path) -> None:
    with watcher_lock(tmp_path):
        assert (tmp_path / LOCK_NAME).is_dir()
    assert not (tmp_path / LOCK_NAME).exists()


def test_lock_removed_on_error(tmp_path: Path) -> None:
    with pytest.raises(RuntimeError), watcher_lock(tmp_path):
        raise RuntimeError("boom")
    assert not (tmp_path / LOCK_NAME).exists()


def test_log_dir_created(tmp_path: Path) -> None:
    with watcher_lock(tmp_path / "new" / "logs"):
        assert (tmp_path / "new" / "logs" / LOCK_NAME).is_dir()


def test_log_dir_resolves_like_hermes_run(tmp_path: Path) -> None:
    from pr_review.instance_lock import log_dir_for

    # same dir rule as hermes-run; the CLI takes the lock only when --watch > 0
    assert log_dir_for(tmp_path, {}) == tmp_path / "logs"
    assert log_dir_for(tmp_path, {"HERMES_LOG_DIR": "/x/y"}) == Path("/x/y")
