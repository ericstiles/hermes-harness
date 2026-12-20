# Project-Specific Agent Rules

`AGENTS.md` holds the general workflow and is identical in every repository
that uses the Hermes harness (`hermes-setup` copies it; do not edit it here).
This file holds the rules and facts that only apply to this repository. Where
the two conflict, this file wins. `hermes-setup` creates this file once and
never changes it again.

## Environment

- Stack: <language and version, package manager>
- Virtualenv / toolchain: <e.g. `.venv/bin/python`; the system interpreter lacks the deps>
- Secrets and host-specific values come from the untracked `.envrc.local`; never
  commit them.

## Quality gate

Must pass before every commit:

```bash
<e.g. ruff check . && ruff format --check . && pytest -q>
```

## File limit

Optional. `bin/hermes-file-limit` checks the files matching the globs below, one
per line (git glob syntax, `**` allowed), when a branch adds or changes them: a
new file may have 200 lines, an existing one may grow to the larger of +10% and
+15 lines, and none may pass 300. A violation fails the run's quality-gate step
and the `hermes-review` checks, and the message names the allowed maximum.
Replace the placeholder to opt in; leave it, or delete this section, and the
check is skipped.

```
<e.g. src/**/*.py>
```

## Conventions

- <repository-specific rules: layout, naming, migrations, dependencies>
