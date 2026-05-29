#!/usr/bin/env bash
set -euo pipefail

# E2E smoke test for jira-janitor-janice using OpenShell Sandbox
# Builds the image, deploys an AgentSandbox CR, runs the agent inside the
# OpenShell sandbox, and validates output — same 15 checks as smoke-test.sh.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Defaults (override via env vars or flags)
IMAGE_REGISTRY="${IMAGE_REGISTRY:-quay.io/$(whoami)}"
IMAGE_NAME="${IMAGE_NAME:-jira-janitor-janice}"
IMAGE_TAG="${IMAGE_TAG:-smoke-test}"
NAMESPACE="${NAMESPACE:-jira-janitor-janice-openshell-test}"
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

E2E smoke test using OpenShell Sandbox. Builds, deploys a Sandbox CR, runs, and validates.

Options:
  --skip-build       Skip image build and push (use existing image)
  --no-cleanup       Keep the test namespace after the test
  --namespace NS     Override namespace (default: jira-janitor-janice-openshell-test)
  --timeout SECS     Sandbox completion timeout (default: 300)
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

# Check OpenShell is running
if ! oc get pods -n openshell -l app.kubernetes.io/name=openshell --no-headers 2>/dev/null | grep -q Running; then
    fail "OpenShell not running in 'openshell' namespace. See openshell/SETUP.md"
    PREREQ_FAIL=true
fi

# Check Sandbox CRD exists
if ! oc api-resources --api-group=agents.x-k8s.io 2>/dev/null | grep -q sandboxes; then
    fail "Sandbox CRD (agents.x-k8s.io/v1alpha1) not found. Install Agent Sandbox CRDs."
    PREREQ_FAIL=true
fi

if [ "$PREREQ_FAIL" = true ]; then
    echo ""
    fail "Prerequisites check failed. Fix the issues above and retry."
    exit 1
fi

pass "All prerequisites met (including OpenShell)"

# --- Build & Push ---
SANDBOX_NAME="smoke-test-$(date +%s)"
LOG_FILE="/tmp/${SANDBOX_NAME}.log"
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
info "Deploying Sandbox to namespace: ${NAMESPACE}"

oc new-project "$NAMESPACE" 2>/dev/null || oc project "$NAMESPACE" 2>/dev/null || true

# Create credentials secret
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
    ADC_FILE="${GOOGLE_APPLICATION_CREDENTIALS:-$HOME/.config/gcloud/application_default_credentials.json}"
    if [ ! -f "$ADC_FILE" ]; then
        fail "Vertex provider requires credentials. Set GOOGLE_APPLICATION_CREDENTIALS or run: gcloud auth application-default login"
        exit 1
    fi
    # Inline the GCP credentials JSON into the secret so the agent can use GCP_CREDENTIALS_JSON
    GCP_CREDS_JSON=$(cat "$ADC_FILE")
    oc create secret generic agent-credentials \
        --from-literal=CLAUDE_CODE_USE_VERTEX="$CLAUDE_CODE_USE_VERTEX" \
        --from-literal=CLOUD_ML_REGION="${CLOUD_ML_REGION:-us-east5}" \
        --from-literal=ANTHROPIC_VERTEX_PROJECT_ID="${ANTHROPIC_VERTEX_PROJECT_ID:-}" \
        --from-literal=GCP_CREDENTIALS_JSON="$GCP_CREDS_JSON" \
        -n "$NAMESPACE" --dry-run=client -o yaml | oc apply -f - >/dev/null
    VERTEX_PROVIDER=true
fi

# Deploy Sandbox CR from template
oc process -f "$PROJECT_ROOT/deploy/openshell/template.yaml" \
    -p IMAGE="$IMAGE" \
    -p NAMESPACE="$NAMESPACE" \
    -p SANDBOX_NAME="$SANDBOX_NAME" \
    -p MAX_TURNS=20 \
    -p DEADLINE_SECONDS="$TIMEOUT" \
    | oc apply -f - >/dev/null

pass "Sandbox CR created: ${SANDBOX_NAME}"

# --- Wait for completion ---
info "Waiting for sandbox pod completion (timeout: ${TIMEOUT}s)..."
ELAPSED=0
POD_STATUS="unknown"
POD_NAME=""

# Wait for the sandbox pod to appear
while [ "$ELAPSED" -lt 60 ] && [ -z "$POD_NAME" ]; do
    POD_NAME=$(oc get pods -n "$NAMESPACE" -l "sandbox=${SANDBOX_NAME}" --no-headers -o custom-columns=NAME:.metadata.name 2>/dev/null | head -1 || true)
    if [ -z "$POD_NAME" ]; then
        printf "."
        sleep 3
        ELAPSED=$((ELAPSED + 3))
    fi
done

if [ -z "$POD_NAME" ]; then
    # Try broader label match
    POD_NAME=$(oc get pods -n "$NAMESPACE" --no-headers -o custom-columns=NAME:.metadata.name 2>/dev/null | grep -v "^$" | head -1 || true)
fi

if [ -z "$POD_NAME" ]; then
    fail "No sandbox pod appeared after 60s. Check: oc get sandbox ${SANDBOX_NAME} -n ${NAMESPACE} -o yaml"
    echo ""
    info "Sandbox status:"
    oc get sandbox "$SANDBOX_NAME" -n "$NAMESPACE" -o yaml 2>&1 || true
    echo ""
    info "Events:"
    oc get events -n "$NAMESPACE" --sort-by='.lastTimestamp' 2>&1 | tail -20 || true

    if [ "$NO_CLEANUP" = false ]; then
        oc delete project "$NAMESPACE" --wait=false 2>/dev/null || true
    fi
    exit 1
fi

pass "Sandbox pod running: ${POD_NAME}"

# Wait for pod to complete
while [ "$ELAPSED" -lt "$TIMEOUT" ]; do
    PHASE=$(oc get pod "$POD_NAME" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "Unknown")

    if [ "$PHASE" = "Succeeded" ]; then
        POD_STATUS="complete"
        break
    fi
    if [ "$PHASE" = "Failed" ]; then
        POD_STATUS="failed"
        break
    fi

    printf "."
    sleep 5
    ELAPSED=$((ELAPSED + 5))
done
echo ""

if [ "$POD_STATUS" = "unknown" ]; then
    POD_STATUS="timeout"
    warn "Sandbox pod timed out after ${TIMEOUT}s"
    PHASE=$(oc get pod "$POD_NAME" -n "$NAMESPACE" -o jsonpath='{.status.phase}' 2>/dev/null || echo "Unknown")
    warn "Pod phase at timeout: ${PHASE}"
fi

# --- Collect logs ---
LOGS=$(oc logs "$POD_NAME" -n "$NAMESPACE" -c agent 2>&1 || oc logs "$POD_NAME" -n "$NAMESPACE" 2>&1 || echo "[ERROR] Failed to fetch logs")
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

# Pod status
TOTAL_CHECKS=$((TOTAL_CHECKS + 1))
if [ "$POD_STATUS" = "complete" ]; then
    pass "Sandbox pod completed successfully"
else
    fail "Sandbox pod status: ${POD_STATUS}"
fi

# Agent lifecycle
check_present "--- Agent starting ---"  "Agent started"
check_present "Provider:"               "Provider detected"
check_present "--- Agent finished ---"  "Agent finished"
check_present "Turns:"                  "Turn count reported"
check_present 'Cost: $'                "Cost tracked"

# Skill execution (container-check output)
check_present "HOSTNAME:"              "Skill executed - hostname"
check_present "DATE:"                  "Skill executed - date"
check_present "PYTHON:"               "Skill executed - python runtime"
check_present "WORKDIR:"              "Skill executed - working directory"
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
info "OPENSHELL SMOKE TEST RESULTS"
echo "========================================"
echo "  Image:     ${IMAGE}"
echo "  Namespace: ${NAMESPACE}"
echo "  Sandbox:   ${SANDBOX_NAME}"
echo "  Pod:       ${POD_NAME}"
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
    oc delete sandbox "$SANDBOX_NAME" -n "$NAMESPACE" --wait=false 2>/dev/null || true
    oc delete project "$NAMESPACE" --wait=false 2>/dev/null || true
    pass "Namespace ${NAMESPACE} marked for deletion"
else
    warn "Skipping cleanup (--no-cleanup). Delete manually:"
    warn "  oc delete sandbox ${SANDBOX_NAME} -n ${NAMESPACE}"
    warn "  oc delete project ${NAMESPACE}"
fi

# Exit with appropriate code
if [ "$FAILURES" -gt 0 ]; then
    exit 1
fi
