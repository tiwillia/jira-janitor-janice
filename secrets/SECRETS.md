# Required Secrets

This agent requires credentials injected as environment variables.
Create an OpenShift Secret with the appropriate values for your provider.

## Provider: Anthropic (default)
| Env Var | Description |
|---------|-------------|
| `ANTHROPIC_API_KEY` | Anthropic API key |

## Provider: AWS Bedrock
| Env Var | Description |
|---------|-------------|
| `CLAUDE_CODE_USE_BEDROCK` | Set to `1` |
| `AWS_REGION` | AWS region (e.g., `us-east-1`) |
| `AWS_ACCESS_KEY_ID` | AWS access key |
| `AWS_SECRET_ACCESS_KEY` | AWS secret key |
| `AWS_BEARER_TOKEN_BEDROCK` | (Alternative) Bedrock API bearer token |

## Provider: Google Vertex
| Env Var | Description |
|---------|-------------|
| `CLAUDE_CODE_USE_VERTEX` | Set to `1` |
| `CLOUD_ML_REGION` | GCP region (e.g., `us-east5`) |
| `ANTHROPIC_VERTEX_PROJECT_ID` | GCP project ID |
| `GOOGLE_APPLICATION_CREDENTIALS` | Path to service account JSON (mount as volume) |

## Creating the Secret

```bash
oc create secret generic agent-credentials \
  --from-literal=ANTHROPIC_API_KEY=sk-ant-... \
  -n jira-janitor-janice
```
