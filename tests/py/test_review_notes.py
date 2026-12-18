"""Reviewer notes: observations posted in the PR comment that never block or file a bead."""

import json
from pathlib import Path

from pr_review.agent import VERDICT_SCHEMA
from pr_review.verdict import Problem, Verdict, parse_verdict, review_comment

ROOT = Path(__file__).resolve().parents[2]
NOTE = "The PR description does not paste the failing test output from before the fix."


def _raw(payload: dict[str, object]) -> str:
    return json.dumps({"structured_output": payload})


def test_parse_verdict_reads_notes() -> None:
    raw = _raw({"approve": True, "summary": "ok", "problems": [], "notes": [f"  {NOTE} ", ""]})
    assert parse_verdict(raw).notes == (NOTE,)


def test_notes_never_block_an_approval() -> None:
    verdict = parse_verdict(
        _raw({"approve": True, "summary": "ok", "problems": [], "notes": [NOTE]})
    )
    assert verdict.approve is True
    assert verdict.blocking() == () and verdict.debt() == ()


def test_a_verdict_without_notes_parses_as_before() -> None:
    assert parse_verdict(_raw({"approve": True, "summary": "ok", "problems": []})).notes == ()


def test_approval_comment_shows_the_notes() -> None:
    text = review_comment(Verdict(True, "Good.", (), notes=(NOTE,)), "abc")
    assert "Approved, merging" in text
    assert "Notes (not blocking):" in text and f"- {NOTE}" in text


def test_changes_needed_comment_shows_the_notes_after_the_problems() -> None:
    verdict = Verdict(False, "Needs work.", (Problem("src/a.py", 3, "T", "D"),), notes=(NOTE,))
    text = review_comment(verdict, "abc")
    assert text.index("Problems:") < text.index("Notes (not blocking):")


def test_comment_without_notes_has_no_notes_section() -> None:
    assert "Notes" not in review_comment(Verdict(True, "Good.", ()), "abc")


def test_schema_offers_notes_without_requiring_them() -> None:
    assert VERDICT_SCHEMA["properties"]["notes"] == {"type": "array", "items": {"type": "string"}}
    assert "notes" not in VERDICT_SCHEMA["required"]


def test_reviewer_instructions_make_the_failing_output_a_note() -> None:
    text = (ROOT / "templates" / "REVIEWER_AGENT.md").read_text()
    approve_rules = text.split("## Approve only when all of these hold", 1)[1].split("\n## ", 1)[0]
    assert "failing output" not in approve_rules
    notes = text.split("`notes`:", 1)[1]
    assert "failing output" in notes and "never block" in notes
