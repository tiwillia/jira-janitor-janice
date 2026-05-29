# Contributing

Contributions from humans and AI agents are welcome. This document covers the workflow and quality gates that apply to both.

## Setup

```bash
git clone <repo-url>
cd jira-janitor-janice
make setup    # installs dependencies + pre-commit hooks
```

This installs Python dependencies via `uv` and configures pre-commit hooks that run automatically on every commit.

## What to change (and what not to)

| Area | Customize? | Notes |
|------|-----------|-------|
| `prompts/` | Yes | Your agent's task and system prompt |
| `skills/` | Yes | Claude Code skill files (.md) |
| `config/settings.json` | Yes | Permission allow/deny rules |
| `config/mcp.json` | Yes | MCP server configurations |
| `deploy/openshift/template.yaml` | Yes | CronJob schedule, resources, namespace |
| `deploy/openshell/template.yaml` | Yes | Sandbox resources, limits (if using OpenShell) |
| `src/agent.py` | No | Pure plumbing — keep it minimal |
| `deploy/Dockerfile` | Rarely | Base image handles most needs |

`src/agent.py` is intentionally thin. Business logic belongs in prompts and skills, not in the entrypoint.

## Quality gates

Every commit must pass the pre-commit hooks. These run automatically if you ran `make setup`, or manually via `make validate`.

### Pre-commit hooks

| Hook | What it checks |
|------|---------------|
| `ruff` | Python lint (rules: E, F, I, UP) with auto-fix |
| `ruff-format` | Python formatting (120 char line length) |
| `check-prompts` | `prompts/initial.md` exists (agent crashes without it) |
| `check-template` | OpenShift template YAML is valid (skipped if `oc` not installed) |

### Full validation

```bash
make validate    # runs all checks: lint + typecheck + template + prompts
```

This runs everything the pre-commit hooks do, plus `pyright` type checking on `src/`.

Individual checks:

```bash
make lint        # ruff check + format check
make format      # auto-format (fixes issues in place)
make typecheck   # pyright type checking
```

## Testing

### Local smoke test

```bash
make smoke-test-local
```

Runs the agent locally with `MAX_TURNS=5`. Requires API credentials in your environment (see `secrets/SECRETS.md`). Validates that the prompt and skills execute correctly.

### End-to-end smoke test

```bash
make smoke-test
```

Builds the container image, deploys to a dedicated OpenShift namespace (`jira-janitor-janice-smoke-test`), triggers a job, waits for completion, and validates the pod logs for expected markers. Cleans up automatically.

Requires: `oc` (logged in), `podman`, and API credentials.

See `examples/smoke-test/README.md` for options and details.

## Making changes

1. Create a branch
2. Make your changes
3. Run `make validate` to check quality gates
4. Run `make smoke-test-local` to verify the agent works
5. Commit (pre-commit hooks run automatically)
6. Push and open a PR

## For AI contributors

AI agents (Claude Code, Ambient, etc.) should follow the same workflow as human contributors. Specifically:

- Run `make validate` before proposing changes — do not skip or override pre-commit hooks
- Do not modify `src/agent.py` unless fixing a bug in the plumbing itself
- Do not add runtime dependencies to `pyproject.toml` without discussion — the only runtime dependency is `claude-agent-sdk`
- Prompt and skill changes are the primary contribution path — these don't require code review of Python files
- Use `make smoke-test-local` to verify changes work before committing
- Keep `config/settings.json` permissions as restrictive as possible — only allow what the agent actually needs

## Project conventions

- Python 3.12+, formatted with ruff (120 char lines)
- `podman` instead of `docker`
- All agent output goes to stdout; errors to stderr
- No business logic in `src/agent.py`
- Provider selection is via environment variables, never hardcoded
- `prompts/initial.md` must always exist — it is the one required file
