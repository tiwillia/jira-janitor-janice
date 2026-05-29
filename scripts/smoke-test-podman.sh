#!/usr/bin/env bash
set -euo pipefail

# Run the smoke test in a local podman container.
# Credentials are passed as env vars to avoid volume mount permission issues
# with rootless podman and 600-permission credential files.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

IMAGE="${IMAGE:-localhost/jira-janitor-janice:latest}"

ENV_ARGS=()
ENV_ARGS+=(-e "MAX_TURNS=${MAX_TURNS:-20}")
ENV_ARGS+=(-e "ANTHROPIC_MODEL=${ANTHROPIC_MODEL:-claude-sonnet-4-6}")

# Detect provider and pass credentials as env vars
if [ -n "${ANTHROPIC_API_KEY:-}" ]; then
    ENV_ARGS+=(-e "ANTHROPIC_API_KEY=$ANTHROPIC_API_KEY")
elif [ -n "${CLAUDE_CODE_USE_BEDROCK:-}" ]; then
    ENV_ARGS+=(-e "CLAUDE_CODE_USE_BEDROCK=$CLAUDE_CODE_USE_BEDROCK")
    ENV_ARGS+=(-e "AWS_REGION=${AWS_REGION:-us-east-1}")
    ENV_ARGS+=(-e "AWS_ACCESS_KEY_ID=${AWS_ACCESS_KEY_ID:-}")
    ENV_ARGS+=(-e "AWS_SECRET_ACCESS_KEY=${AWS_SECRET_ACCESS_KEY:-}")
    [ -n "${AWS_BEARER_TOKEN_BEDROCK:-}" ] && ENV_ARGS+=(-e "AWS_BEARER_TOKEN_BEDROCK=$AWS_BEARER_TOKEN_BEDROCK")
elif [ -n "${CLAUDE_CODE_USE_VERTEX:-}" ]; then
    ENV_ARGS+=(-e "CLAUDE_CODE_USE_VERTEX=$CLAUDE_CODE_USE_VERTEX")
    ENV_ARGS+=(-e "CLOUD_ML_REGION=${CLOUD_ML_REGION:-us-east5}")
    ENV_ARGS+=(-e "ANTHROPIC_VERTEX_PROJECT_ID=${ANTHROPIC_VERTEX_PROJECT_ID:-}")
    # Pass GCP credentials as JSON content to avoid volume mount permission issues
    ADC_FILE="${GOOGLE_APPLICATION_CREDENTIALS:-$HOME/.config/gcloud/application_default_credentials.json}"
    if [ -f "$ADC_FILE" ]; then
        ENV_ARGS+=(-e "GCP_CREDENTIALS_JSON=$(cat "$ADC_FILE")")
    else
        echo "ERROR: GCP credentials not found at $ADC_FILE"
        echo "Run: gcloud auth application-default login"
        exit 1
    fi
else
    echo "ERROR: No API credentials set."
    echo "Export ANTHROPIC_API_KEY, or set CLAUDE_CODE_USE_BEDROCK/CLAUDE_CODE_USE_VERTEX."
    exit 1
fi

echo "Running smoke test in container: ${IMAGE}"
podman run --rm "${ENV_ARGS[@]}" "$IMAGE"
