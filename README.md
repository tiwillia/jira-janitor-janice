# Jira Janitor Janice

A Claude agent that classifies Jira issues into Red Hat Sankey Activity Type categories. Runs as an OpenShift CronJob or one-off Job, optionally inside an NVIDIA OpenShell sandbox.

## What It Does

Janice finds Jira issues that are missing an Activity Type and classifies them into one of six Sankey capacity allocation categories:

- Associate Wellness & Development
- Incidents & Support
- Security & Compliance
- Quality / Stability / Reliability
- Future Sustainability
- Product / Portfolio Work

It reads each issue's summary, description, labels, and parent context, applies classification rules, and generates a report. In non-dry-run mode, it writes the Activity Type back to Jira via the `customfield_10464` field.

## Prerequisites

- An Atlassian API token with access to the target Jira project on `redhat.atlassian.net`
- A Claude API provider (Anthropic, AWS Bedrock, or Google Vertex)
- OpenShift cluster (for deployment) or local Python 3.12+ (for development)

## Quick Start

```bash
# Install dependencies
make setup

# Set credentials
export ANTHROPIC_API_KEY=sk-ant-...
export JIRA_USERNAME=user@redhat.com
export JIRA_API_TOKEN=...

# Run locally (dry-run by default)
SANKEY_PROJECT_KEY=ROSAENG make run-local

# Override defaults
SANKEY_PROJECT_KEY=OCM SANKEY_ISSUE_TYPE=Story SANKEY_MAX_ISSUES=10 make run-local
```

## Configuration

### Environment Variables

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `SANKEY_PROJECT_KEY` | Yes | — | Jira project key (e.g., `ROSAENG`, `OCM`) |
| `SANKEY_ISSUE_TYPE` | No | `Epic` | Issue type to classify |
| `SANKEY_MAX_ISSUES` | No | `50` | Maximum issues to process per run |
| `SANKEY_DRY_RUN` | No | `true` | When `true`, classify without updating Jira |
| `ANTHROPIC_MODEL` | No | SDK default | Claude model to use |
| `MAX_TURNS` | No | `50` | Maximum agent turns per run |

See `secrets/SECRETS.md` for Claude API and Jira credential setup.

### MCP Server

The agent connects to Jira through the `mcp-atlassian` MCP server, configured in `config/mcp.json`. The server is started automatically via `uvx mcp-atlassian` at runtime. Credentials are read from `JIRA_USERNAME` and `JIRA_API_TOKEN` environment variables.

## Deployment

### OpenShift CronJob

```bash
# Create namespace and credentials
oc new-project jira-janitor-janice
oc create secret generic agent-credentials \
  --from-literal=ANTHROPIC_API_KEY=sk-ant-... \
  --from-literal=JIRA_USERNAME=user@redhat.com \
  --from-literal=JIRA_API_TOKEN=... \
  -n jira-janitor-janice

# Build and push image
make build push

# Deploy (SANKEY_PROJECT_KEY is required)
make deploy-openshift SANKEY_PROJECT_KEY=ROSAENG

# Trigger a run
make run-job

# View output
make logs
```

### OpenShell Sandbox

For kernel-level sandboxing (Landlock filesystem, seccomp, network egress filtering):

```bash
make deploy-openshell SANKEY_PROJECT_KEY=ROSAENG
```

See `openshell/SETUP.md` for cluster setup instructions.

### Template Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `SANKEY_PROJECT_KEY` | *(required)* | Jira project key to classify |
| `SANKEY_ISSUE_TYPE` | `Epic` | Issue type to classify |
| `SANKEY_MAX_ISSUES` | `50` | Max issues per run |
| `SANKEY_DRY_RUN` | `true` | Classify without updating Jira |
| `SCHEDULE` | `0 9 * * 1-5` | Cron schedule (weekdays 9 AM ET) |
| `TIMEZONE` | `America/New_York` | CronJob timezone |
| `ANTHROPIC_MODEL` | `claude-sonnet-4-6` | Claude model |
| `MAX_TURNS` | `50` | Max agent turns |
| `DEADLINE_SECONDS` | `1800` | Hard time limit (30 min) |

## Development

```bash
make validate      # Lint + typecheck + template check + prompt check
make format        # Auto-format Python code
make run-local     # Run agent locally
make build         # Build container image
```

## How It Works

1. `src/agent.py` loads the prompt from `prompts/initial.md`, the skill from `skills/categorize-activity-types/`, and MCP config from `config/mcp.json`
2. The agent invokes the `/categorize-activity-types` skill in batch mode
3. The skill queries Jira for issues without an Activity Type set, classifies each one, and generates a report
4. If `SANKEY_DRY_RUN=false`, the skill updates each issue's Activity Type field in Jira
5. Artifacts (`classifications.json`, `report.md`) are saved to `.work/activity-type-classifier/`

## Project Structure

| Path | Purpose |
|------|---------|
| `prompts/initial.md` | Agent task definition |
| `skills/categorize-activity-types/` | Classification skill (SKILL.md, guidance, scripts) |
| `config/mcp.json` | MCP server configuration (mcp-atlassian) |
| `config/settings.json` | Tool permission rules |
| `src/agent.py` | Agent entrypoint (loads config, runs SDK) |
| `deploy/openshift/template.yaml` | OpenShift CronJob template |
| `deploy/openshell/template.yaml` | OpenShell Sandbox template |
| `secrets/SECRETS.md` | Credential documentation |
