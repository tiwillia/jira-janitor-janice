# Required Secrets

This agent requires credentials injected as environment variables.
Create an OpenShift Secret with the appropriate values for your provider.

## Claude API Provider

### Provider: Anthropic (default)
| Env Var | Description |
|---------|-------------|
| `ANTHROPIC_API_KEY` | Anthropic API key |

### Provider: AWS Bedrock
| Env Var | Description |
|---------|-------------|
| `CLAUDE_CODE_USE_BEDROCK` | Set to `1` |
| `AWS_REGION` | AWS region (e.g., `us-east-1`) |
| `AWS_ACCESS_KEY_ID` | AWS access key |
| `AWS_SECRET_ACCESS_KEY` | AWS secret key |
| `AWS_BEARER_TOKEN_BEDROCK` | (Alternative) Bedrock API bearer token |

### Provider: Google Vertex
| Env Var | Description |
|---------|-------------|
| `CLAUDE_CODE_USE_VERTEX` | Set to `1` |
| `CLOUD_ML_REGION` | GCP region (e.g., `us-east5`) |
| `ANTHROPIC_VERTEX_PROJECT_ID` | GCP project ID |
| `GOOGLE_APPLICATION_CREDENTIALS` | Path to service account JSON (mount as volume) |

## Jira (mcp-atlassian)

The agent uses the `mcp-atlassian` MCP server to access Jira. These credentials are referenced in `config/mcp.json` and must be available as environment variables.

| Env Var | Description |
|---------|-------------|
| `JIRA_USERNAME` | Atlassian account email (e.g., `user@redhat.com`) |
| `JIRA_API_TOKEN` | Atlassian API token (generate at https://id.atlassian.com/manage-profile/security/api-tokens) |

`JIRA_URL` is hardcoded to `https://redhat.atlassian.net` in `config/mcp.json`.

## Creating the Secret

```bash
oc create secret generic agent-credentials \
  --from-literal=ANTHROPIC_API_KEY=sk-ant-... \
  --from-literal=JIRA_USERNAME=user@redhat.com \
  --from-literal=JIRA_API_TOKEN=... \
  -n jira-janitor-janice
```
