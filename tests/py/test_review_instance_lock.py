"""hermes-review --watch: one watcher per repo (bead s89)."""

from __future__ import annotations

import logging
import os
from pathlib import Path
from types import SimpleNamespace

import pytest

from pr_review import __main__ as cli
from pr_review.instance_lock import LOCK_NAME, WatcherRunning, log_dir_for, watcher_lock
from pr_review.shell import Result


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
    assert log_dir_for(tmp_path, {}) == tmp_path / "logs"
    assert log_dir_for(tmp_path, {"HERMES_LOG_DIR": "/x/y"}) == Path("/x/y")


@pytest.fixture
def cli_env(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> list[int | None]:
    """Run cli._main with no git, config, GitHub or sleeping; returns the --pr of each pass."""
    passes: list[int | None] = []
    monkeypatch.setenv("HERMES_LOG_DIR", str(tmp_path / "logs"))
    monkeypatch.setattr(cli, "run", lambda cmd, **kw: Result(0, str(tmp_path), ""))
    monkeypatch.setattr(
        cli, "load_config", lambda repo, home: SimpleNamespace(checks=[], instructions="")
    )
    monkeypatch.setattr(cli, "run_pass", lambda ctx, only: passes.append(only) or 0)
    return passes


def test_cli_second_watcher_exits_3_and_logs_pid(
    tmp_path: Path, cli_env: list[int | None], caplog: pytest.LogCaptureFixture
) -> None:
    with caplog.at_level(logging.INFO, logger="pr_review"), watcher_lock(tmp_path / "logs"):
        assert cli.main(["--dry-run", "--skip-agent", "--watch", "60"]) == 3
    assert f"pid {os.getpid()}" in caplog.text
    assert cli_env == []  # refused before any review pass


def test_cli_watch_releases_lock_after_ctrl_c(
    tmp_path: Path, cli_env: list[int | None], monkeypatch: pytest.MonkeyPatch
) -> None:
    def interrupt(seconds: float) -> None:
        assert (tmp_path / "logs" / LOCK_NAME).is_dir()  # held while watching
        raise KeyboardInterrupt

    monkeypatch.setattr(cli, "wait_for_next_pass", interrupt)
    assert cli.main(["--dry-run", "--skip-agent", "--watch", "60"]) == 0
    assert not (tmp_path / "logs" / LOCK_NAME).exists()


@pytest.mark.parametrize("extra", [[], ["--pr", "7"]])
def test_one_shot_not_locked(tmp_path: Path, cli_env: list[int | None], extra: list[str]) -> None:
    with watcher_lock(tmp_path / "logs"):  # a watcher is running
        assert cli.main(["--dry-run", "--skip-agent", *extra]) == 0
        assert (tmp_path / "logs" / LOCK_NAME / "pid").read_text().strip() == str(os.getpid())
    assert cli_env == [7 if extra else None]
