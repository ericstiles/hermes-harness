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

Optional, and not enforced yet: the `bin/hermes-file-limit` checker is still to
come. Once it exists it will check the files matching the globs below, one per
line, and report any that grow past their allowed size. Replace the placeholder
to opt in; leave it, or delete this section, and the check is skipped.

```
<e.g. src/**/*.py>
```

## Conventions

- <repository-specific rules: layout, naming, migrations, dependencies>
