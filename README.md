# Jira-Janitor-Janice

An AI-powered Jira janitor agent running on OpenShift inside an NVIDIA OpenShell sandbox.

## Quick Start

```bash
# 1. Fork and clone
git clone <your-fork-url>
cd jira-janitor-janice

# 2. Install dependencies
make setup

# 3. Edit the agent's task
$EDITOR prompts/initial.md

# 4. Test locally (set credentials for your provider — see Providers section)
export ANTHROPIC_API_KEY=sk-ant-...   # or set Bedrock/Vertex env vars instead
make run-local

# 5. Build and push the container image
make build
make push

# 6. Deploy to OpenShift
oc new-project jira-janitor-janice
oc create secret generic agent-credentials \
  --from-literal=ANTHROPIC_API_KEY=sk-ant-... \
  -n jira-janitor-janice
make deploy-openshift

# 7. Trigger a run
make run-job

# 8. View output
make logs
```

## What to Customize

| File | What it does | Must edit? |
|------|-------------|------------|
| `prompts/initial.md` | The task your agent executes | **Yes** |
| `prompts/system.md` | System prompt override | Optional |
| `skills/*.md` | Claude Code skills | Optional |
| `config/settings.json` | Permission allow/deny rules | Recommended |
| `config/mcp.json` | MCP server configurations | Optional |
| `deploy/openshift/template.yaml` | CronJob schedule, resources, namespace | Recommended |
| `deploy/openshell/template.yaml` | Sandbox resources, limits | If using OpenShell |
| `openshell/policy.yaml` | Network/filesystem sandbox policy | If using OpenShell |

## How It Works

The agent runs as a Kubernetes CronJob (or one-off Job). On each run:

1. The container starts and runs `src/agent.py`
2. `agent.py` reads your prompts, settings, and skills from well-known paths
3. It calls the Claude Agent SDK with your configuration
4. All agent output goes to stdout (captured by pod logs)
5. The Job completes and the pod is cleaned up after 24 hours

## Providers

The agent supports three Claude API providers. Set credentials via the `agent-credentials` Secret:

| Provider | Required env vars |
|----------|------------------|
| Anthropic (default) | `ANTHROPIC_API_KEY` |
| AWS Bedrock | `CLAUDE_CODE_USE_BEDROCK=1`, `AWS_REGION`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` |
| Google Vertex | `CLAUDE_CODE_USE_VERTEX=1`, `CLOUD_ML_REGION`, `ANTHROPIC_VERTEX_PROJECT_ID`, `GOOGLE_APPLICATION_CREDENTIALS` |

See `secrets/SECRETS.md` for details.

## OpenShell (Optional)

For kernel-level sandboxing (Landlock filesystem, seccomp, network egress filtering), install NVIDIA OpenShell on your cluster. See `openshell/SETUP.md` for instructions.

## Development

```bash
make validate      # Lint + typecheck + template check + prompt check
make format        # Auto-format Python code
make lint          # Lint only
make typecheck     # Type-check only
```

## Template Parameters

The OpenShift Template accepts these parameters (override with `-p`):

| Parameter | Default | Description |
|-----------|---------|-------------|
| `NAMESPACE` | `jira-janitor-janice` | Target namespace |
| `IMAGE` | `quay.io/OWNER/jira-janitor-janice:latest` | Container image |
| `SCHEDULE` | `0 9 * * 1-5` | Cron schedule (weekdays 9 AM) |
| `TIMEZONE` | `America/New_York` | CronJob timezone |
| `MAX_TURNS` | `50` | Max agent turns per run |
| `DEADLINE_SECONDS` | `1800` | Hard time limit (30 min) |
| `CPU_REQUEST` | `500m` | CPU request |
| `MEMORY_LIMIT` | `2Gi` | Memory limit |

## Manual Triggers

```bash
# From the CronJob (simplest)
oc create job jira-janitor-janice-manual-$(date +%s) --from=cronjob/jira-janitor-janice -n jira-janitor-janice

# Via Kubernetes API (for external systems)
TOKEN=$(oc create token jira-janitor-janice --duration=1h -n jira-janitor-janice)
curl -k -X POST -H "Authorization: Bearer $TOKEN" \
  "$(oc whoami --show-server)/apis/batch/v1/namespaces/jira-janitor-janice/jobs" \
  -d @job-payload.json
```
