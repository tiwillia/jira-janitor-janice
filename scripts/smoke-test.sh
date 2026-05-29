#!/usr/bin/env bash
set -euo pipefail

# E2E smoke test for jira-janitor-janice
# Builds the image, deploys to OpenShift, runs the agent, and validates output.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Defaults (override via env vars or flags)
IMAGE_REGISTRY="${IMAGE_REGISTRY:-quay.io/$(whoami)}"
IMAGE_NAME="${IMAGE_NAME:-jira-janitor-janice}"
IMAGE_TAG="${IMAGE_TAG:-smoke-test}"
NAMESPACE="${NAMESPACE:-jira-janitor-janice-smoke-test}"
TIMEOUT="${TIMEOUT:-300}"
SKIP_BUILD=false
NO_CLEANUP=false
VERTEX_PROVIDER=false

IMAGE="${IMAGE_REGISTRY}/${IMAGE_NAME}:${IMAGE_TAG}"

# --- Colors ---
if [ -t 1 ]; then
    GREEN='\033[0;32m'
    RED='\033[0;31m'
    YELLOW='\033[0;33m'
    BOLD='\033[1m'
    RESET='\033[0m'
else
    GREEN='' RED='' YELLOW='' BOLD='' RESET=''
fi

# --- Helpers ---
FAILURES=0
pass() { echo -e "  ${GREEN}[PASS]${RESET} $1"; }
fail() { echo -e "  ${RED}[FAIL]${RESET} $1"; FAILURES=$((FAILURES + 1)); }
info() { echo -e "${BOLD}$1${RESET}"; }
warn() { echo -e "${YELLOW}[WARN]${RESET} $1"; }

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

E2E smoke test for jira-janitor-janice. Builds, deploys, runs, and validates.

Options:
  --skip-build       Skip image build and push (use existing image)
  --no-cleanup       Keep the test namespace after the test
  --namespace NS     Override namespace (default: jira-janitor-janice-smoke-test)
  --timeout SECS     Job completion timeout (default: 300)
  --tls-verify       Enable TLS verification for podman push (default: disabled)
  -h, --help         Show this help
EOF
    exit 0
}

# --- Parse args ---
TLS_VERIFY=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-build)   SKIP_BUILD=true; shift ;;
        --no-cleanup)   NO_CLEANUP=true; shift ;;
        --namespace)    NAMESPACE="$2"; shift 2 ;;
        --timeout)      TIMEOUT="$2"; shift 2 ;;
        --tls-verify)   TLS_VERIFY=true; shift ;;
        -h|--help)      usage ;;
        *) echo "Unknown option: $1"; usage ;;
    esac
done

# --- Prerequisites ---
info "Checking prerequisites..."

PREREQ_FAIL=false

if ! command -v oc &>/dev/null; then
    fail "oc CLI not found. Install: https://mirror.openshift.com/pub/openshift-v4/clients/ocp/latest/"
    PREREQ_FAIL=true
fi

if [ "$SKIP_BUILD" = false ] && ! command -v podman &>/dev/null; then
    fail "podman not found (required for build). Install podman or use --skip-build."
    PREREQ_FAIL=true
fi

if ! oc whoami &>/dev/null; then
    fail "Not logged in to OpenShift. Run: oc login <cluster-url>"
    PREREQ_FAIL=true
fi

if [ -z "${ANTHROPIC_API_KEY:-}" ] && [ -z "${CLAUDE_CODE_USE_BEDROCK:-}" ] && [ -z "${CLAUDE_CODE_USE_VERTEX:-}" ]; then
    fail "No API credentials set. Export ANTHROPIC_API_KEY, or set CLAUDE_CODE_USE_BEDROCK/CLAUDE_CODE_USE_VERTEX."
    PREREQ_FAIL=true
fi

if [ ! -f "$PROJECT_ROOT/prompts/initial.md" ]; then
    fail "prompts/initial.md not found."
    PREREQ_FAIL=true
fi

if [ "$PREREQ_FAIL" = true ]; then
    echo ""
    fail "Prerequisites check failed. Fix the issues above and retry."
    exit 1
fi

pass "All prerequisites met"

# --- Build & Push ---
JOB_NAME="smoke-test-$(date +%s)"
LOG_FILE="/tmp/${JOB_NAME}.log"
START_TIME=$(date +%s)

if [ "$SKIP_BUILD" = false ]; then
    info "Building image: ${IMAGE}"
    if ! make -C "$PROJECT_ROOT" build IMAGE_REGISTRY="$IMAGE_REGISTRY" IMAGE_NAME="$IMAGE_NAME" IMAGE_TAG="$IMAGE_TAG" 2>&1; then
        fail "Image build failed."
        exit 1
    fi
    pass "Image built"

    info "Pushing image: ${IMAGE}"
    PUSH_ARGS=""
    if [ "$TLS_VERIFY" = false ]; then
        PUSH_ARGS="--tls-verify=false"
    fi
    if ! podman push "$IMAGE" $PUSH_ARGS 2>&1; then
        fail "Image push failed. You may need to run: podman login ${IMAGE_REGISTRY}"
        exit 1
    fi
    pass "Image pushed"
else
    warn "Skipping build (--skip-build)"
fi

# --- Deploy ---
info "Deploying to namespace: ${NAMESPACE}"

oc new-project "$NAMESPACE" 2>/dev/null || oc project "$NAMESPACE" 2>/dev/null || true

# Create secret (idempotent)
if [ -n "${ANTHROPIC_API_KEY:-}" ]; then
    oc create secret generic agent-credentials \
        --from-literal=ANTHROPIC_API_KEY="$ANTHROPIC_API_KEY" \
        -n "$NAMESPACE" --dry-run=client -o yaml | oc apply -f - >/dev/null
elif [ -n "${CLAUDE_CODE_USE_BEDROCK:-}" ]; then
    oc create secret generic agent-credentials \
        --from-literal=CLAUDE_CODE_USE_BEDROCK="$CLAUDE_CODE_USE_BEDROCK" \
        --from-literal=AWS_REGION="${AWS_REGION:-us-east-1}" \
        --from-literal=AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-}" \
        --from-literal=AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-}" \
        -n "$NAMESPACE" --dry-run=client -o yaml | oc apply -f - >/dev/null
elif [ -n "${CLAUDE_CODE_USE_VERTEX:-}" ]; then
    # Find ADC credentials file
    ADC_FILE="${GOOGLE_APPLICATION_CREDENTIALS:-$HOME/.config/gcloud/application_default_credentials.json}"
    if [ ! -f "$ADC_FILE" ]; then
        fail "Vertex provider requires credentials. Set GOOGLE_APPLICATION_CREDENTIALS or run: gcloud auth application-default login"
        exit 1
    fi
    oc create secret generic agent-credentials \
        --from-literal=CLAUDE_CODE_USE_VERTEX="$CLAUDE_CODE_USE_VERTEX" \
        --from-literal=CLOUD_ML_REGION="${CLOUD_ML_REGION:-us-east5}" \
        --from-literal=ANTHROPIC_VERTEX_PROJECT_ID="${ANTHROPIC_VERTEX_PROJECT_ID:-}" \
        -n "$NAMESPACE" --dry-run=client -o yaml | oc apply -f - >/dev/null
    # Mount ADC as a separate secret
    oc create secret generic gcp-credentials \
        --from-file=credentials.json="$ADC_FILE" \
        -n "$NAMESPACE" --dry-run=client -o yaml | oc apply -f - >/dev/null
    VERTEX_PROVIDER=true
fi

# Deploy template (never-fire schedule, low resource limits for smoke test)
oc process -f "$PROJECT_ROOT/deploy/openshift/template.yaml" \
    -p IMAGE="$IMAGE" \
    -p NAMESPACE="$NAMESPACE" \
    -p MAX_TURNS=20 \
    -p DEADLINE_SECONDS=300 \
    -p "SCHEDULE=0 0 31 2 *" \
    | oc apply -f - >/dev/null

# For Vertex, patch the CronJob to mount the GCP credentials
if [ "${VERTEX_PROVIDER:-}" = true ]; then
    oc patch cronjob/jira-janitor-janice -n "$NAMESPACE" --type=json -p '[
        {"op":"add","path":"/spec/jobTemplate/spec/template/spec/volumes","value":[{"name":"gcp-creds","secret":{"secretName":"gcp-credentials"}}]},
        {"op":"add","path":"/spec/jobTemplate/spec/template/spec/containers/0/volumeMounts","value":[{"name":"gcp-creds","mountPath":"/var/run/secrets/gcp","readOnly":true}]},
        {"op":"add","path":"/spec/jobTemplate/spec/template/spec/containers/0/env/-","value":{"name":"GOOGLE_APPLICATION_CREDENTIALS","value":"/var/run/secrets/gcp/credentials.json"}}
    ]' >/dev/null
fi

pass "Deployed to ${NAMESPACE}"

# --- Trigger Job ---
info "Triggering job: ${JOB_NAME}"
oc create job "$JOB_NAME" --from=cronjob/jira-janitor-janice -n "$NAMESPACE" >/dev/null
pass "Job created"

# --- Wait for completion ---
info "Waiting for job completion (timeout: ${TIMEOUT}s)..."
ELAPSED=0
JOB_STATUS="unknown"

while [ "$ELAPSED" -lt "$TIMEOUT" ]; do
    COMPLETE=$(oc get job "$JOB_NAME" -n "$NAMESPACE" -o jsonpath='{.status.conditions[?(@.type=="Complete")].status}' 2>/dev/null || true)
    FAILED=$(oc get job "$JOB_NAME" -n "$NAMESPACE" -o jsonpath='{.status.conditions[?(@.type=="Failed")].status}' 2>/dev/null || true)

    if [ "$COMPLETE" = "True" ]; then
        JOB_STATUS="complete"
        break
    fi
    if [ "$FAILED" = "True" ]; then
        JOB_STATUS="failed"
        break
    fi

    printf "."
    sleep 5
    ELAPSED=$((ELAPSED + 5))
done
echo ""

if [ "$JOB_STATUS" = "unknown" ]; then
    JOB_STATUS="timeout"
    warn "Job timed out after ${TIMEOUT}s"
fi

# --- Collect logs ---
LOGS=$(oc logs "job/$JOB_NAME" -n "$NAMESPACE" 2>&1 || echo "[ERROR] Failed to fetch logs")
echo "$LOGS" > "$LOG_FILE"

# --- Validate ---
info "Validating output..."

TOTAL_CHECKS=0
check_present() {
    TOTAL_CHECKS=$((TOTAL_CHECKS + 1))
    if echo "$LOGS" | grep -qF -- "$1"; then
        pass "$2"
    else
        fail "$2 (expected: \"$1\")"
    fi
}

check_absent() {
    TOTAL_CHECKS=$((TOTAL_CHECKS + 1))
    if echo "$LOGS" | grep -qF -- "$1"; then
        fail "$2 (found: \"$1\")"
    else
        pass "$2"
    fi
}

# Job status
TOTAL_CHECKS=$((TOTAL_CHECKS + 1))
if [ "$JOB_STATUS" = "complete" ]; then
    pass "Job completed successfully"
else
    fail "Job status: ${JOB_STATUS}"
fi

# Agent lifecycle
check_present "--- Agent starting ---"  "Agent started"
check_present "Provider:"               "Provider detected"
check_present "--- Agent finished ---"  "Agent finished"
check_present "Turns:"                  "Turn count reported"
check_present 'Cost: $'                "Cost tracked"

# Skill execution (container-check output)
check_present "HOSTNAME:"              "Skill executed — hostname"
check_present "DATE:"                  "Skill executed — date"
check_present "PYTHON:"               "Skill executed — python runtime"
check_present "WORKDIR:"              "Skill executed — working directory"
check_present "PROMPT_FILE:"          "Prompts mounted in container"
check_present "SKILLS_COUNT:"         "Skills mounted in container"
check_present "SETTINGS_EXISTS:"      "Settings mounted in container"

# Sentinel
check_present "SMOKE_TEST_PASSED"     "Smoke test sentinel"

# Error absence
check_absent "FATAL:"                 "No fatal errors"

# --- Report ---
END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))
PASSED=$((TOTAL_CHECKS - FAILURES))

echo ""
echo "========================================"
info "SMOKE TEST RESULTS"
echo "========================================"
echo "  Image:     ${IMAGE}"
echo "  Namespace: ${NAMESPACE}"
echo "  Job:       ${JOB_NAME}"
echo "  Duration:  ${DURATION}s"
echo "  Checks:    ${PASSED}/${TOTAL_CHECKS} passed"
echo ""

if [ "$FAILURES" -eq 0 ]; then
    echo -e "  Result: ${GREEN}${BOLD}PASS${RESET}"
else
    echo -e "  Result: ${RED}${BOLD}FAIL${RESET} (${FAILURES} check(s) failed)"
    echo ""
    echo "  Full logs saved to: ${LOG_FILE}"
fi
echo "========================================"

# --- Cleanup ---
if [ "$NO_CLEANUP" = false ]; then
    echo ""
    info "Cleaning up..."
    oc delete project "$NAMESPACE" --wait=false 2>/dev/null || true
    pass "Namespace ${NAMESPACE} marked for deletion"
else
    warn "Skipping cleanup (--no-cleanup). Delete manually: oc delete project ${NAMESPACE}"
fi

# Exit with appropriate code
if [ "$FAILURES" -gt 0 ]; then
    exit 1
fi
