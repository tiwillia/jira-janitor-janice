# jira-janitor-janice

A scaffold for running Claude agents as Jobs/CronJobs on OpenShift inside NVIDIA OpenShell sandboxes. Fork the repo, customize `prompts/`, `skills/`, and `config/`, deploy.

## Project Structure

| Directory | Purpose | Customize? |
|-----------|---------|------------|
| `prompts/initial.md` | The task the agent executes (REQUIRED) | Yes — this is your agent's mission |
| `prompts/system.md` | System prompt override (optional) | Yes — omit to use Claude Code defaults |
| `skills/` | Claude Code skill files (.md) | Yes — drop skill files here |
| `config/settings.json` | Permission allow/deny rules | Yes — tune for your agent's needs |
| `config/mcp.json` | MCP server definitions | Yes — add MCP servers your agent needs |
| `src/agent.py` | Thin entrypoint — loads config, runs SDK | No — keep this minimal |
| `deploy/openshift/template.yaml` | OpenShift CronJob Template | Yes — adjust resources, schedule |
| `deploy/openshell/template.yaml` | OpenShell Sandbox Template | Yes — adjust resources, limits |
| `deploy/Dockerfile` | Container image build | Rarely — base image handles most needs |
| `openshell/` | OpenShell Helm values + sandbox policy | Yes — tune network/filesystem policy |

## Development Commands

    make setup         # Install deps + pre-commit hooks (run once after clone)
    make run-local     # Run agent locally
    make validate      # Lint, typecheck, template check, prompt check
    make build         # Build container image
    make deploy-openshift   # Deploy as CronJob to OpenShift
    make deploy-openshell   # Deploy as OpenShell sandbox
    make run-job       # Trigger a one-off run

## Conventions

- `src/agent.py` is pure plumbing — no business logic. All intelligence lives in `prompts/` and `skills/`.
- All agent output goes to stdout. Pod logs capture everything.
- Provider selection is via env vars (`ANTHROPIC_API_KEY`, `CLAUDE_CODE_USE_BEDROCK`, `CLAUDE_CODE_USE_VERTEX`).
- Run `make validate` before committing. Pre-commit hooks enforce this automatically.

## How agent.py loads configuration

1. Reads `prompts/initial.md` (required) and `prompts/system.md` (optional)
2. Reads `config/settings.json` for permission rules
3. Reads `config/mcp.json` for MCP server definitions
4. Copies `skills/*.md` into the Claude Code skills directory
5. Passes everything to `claude-agent-sdk` via `ClaudeAgentOptions`
