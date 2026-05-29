IMAGE_REGISTRY ?= quay.io/$(USER)
IMAGE_NAME ?= jira-janitor-janice
IMAGE_TAG ?= latest
NAMESPACE ?= jira-janitor-janice
SANKEY_PROJECT_KEY ?=
IMAGE = $(IMAGE_REGISTRY)/$(IMAGE_NAME):$(IMAGE_TAG)

# --- Setup ---

.PHONY: setup
setup: install  ## Install dependencies and pre-commit hooks
	uvx pre-commit install

.PHONY: install
install:  ## Install dependencies
	uv sync

# --- Local development ---

.PHONY: run-local
run-local:  ## Run agent locally
	python -m src.agent

# --- Container ---

.PHONY: build
build:  ## Build container image
	podman build -t $(IMAGE) -f deploy/Dockerfile .

.PHONY: push
push: build  ## Build and push container image
	podman push $(IMAGE)

# --- OpenShift ---

.PHONY: deploy-openshift
deploy-openshift:  ## Deploy as CronJob to OpenShift (requires SANKEY_PROJECT_KEY=...)
	@test -n "$(SANKEY_PROJECT_KEY)" || (echo "ERROR: SANKEY_PROJECT_KEY is required" && exit 1)
	oc process -f deploy/openshift/template.yaml -p IMAGE=$(IMAGE) -p NAMESPACE=$(NAMESPACE) -p SANKEY_PROJECT_KEY=$(SANKEY_PROJECT_KEY) | oc apply -f -

.PHONY: deploy-openshell
deploy-openshell:  ## Deploy as OpenShell sandbox on OpenShift (requires SANKEY_PROJECT_KEY=...)
	@test -n "$(SANKEY_PROJECT_KEY)" || (echo "ERROR: SANKEY_PROJECT_KEY is required" && exit 1)
	oc process -f deploy/openshell/template.yaml -p IMAGE=$(IMAGE) -p NAMESPACE=$(NAMESPACE) -p SANKEY_PROJECT_KEY=$(SANKEY_PROJECT_KEY) | oc apply -f -

.PHONY: run-job
run-job:  ## Trigger a one-off job run
	oc create job $(IMAGE_NAME)-$$(date +%s) --from=cronjob/$(IMAGE_NAME) -n $(NAMESPACE)

.PHONY: logs
logs:  ## Tail logs from most recent job pod
	oc logs -f -l app=$(IMAGE_NAME) --tail=100 -n $(NAMESPACE)

# --- Validation ---

.PHONY: lint
lint:  ## Lint and format-check Python code
	uvx ruff check src/
	uvx ruff format --check src/

.PHONY: format
format:  ## Auto-format Python code
	uvx ruff format src/

.PHONY: typecheck
typecheck:  ## Type-check Python code
	uvx pyright src/

.PHONY: check-template
check-template:  ## Validate OpenShift templates
	oc process -f deploy/openshift/template.yaml --local -p SANKEY_PROJECT_KEY=TEST -o yaml > /dev/null
	oc process -f deploy/openshell/template.yaml --local -p SANKEY_PROJECT_KEY=TEST -o yaml > /dev/null

.PHONY: check-prompts
check-prompts:  ## Verify required prompt files exist
	@test -f prompts/initial.md || (echo "ERROR: prompts/initial.md is required" && exit 1)
	@echo "Prompts OK"

.PHONY: validate
validate: lint typecheck check-template check-prompts  ## Run all validation checks

# --- Smoke test ---

.PHONY: smoke-test
smoke-test:  ## Run end-to-end smoke test on OpenShift
	./scripts/smoke-test.sh

.PHONY: smoke-test-local
smoke-test-local:  ## Run smoke test locally (no OpenShift required)
	MAX_TURNS=20 python -m src.agent

.PHONY: smoke-test-podman
smoke-test-podman: build  ## Run smoke test in local container (no OpenShift required)
	@IMAGE=$(IMAGE) scripts/smoke-test-podman.sh

.PHONY: smoke-test-openshell
smoke-test-openshell:  ## Run smoke test inside an OpenShell sandbox on OpenShift
	./scripts/smoke-test-openshell.sh

# --- OpenShell (one-time setup) ---

.PHONY: setup-openshell
setup-openshell:  ## Install OpenShell on the cluster
	@echo "See openshell/SETUP.md for manual steps"
	@echo "Requires: helm, oc, privileged SCC"
