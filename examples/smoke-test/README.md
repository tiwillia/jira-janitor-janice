# Smoke Test

The project ships with a default prompt and skill that serve as an end-to-end smoke test. They verify the full fork-customize-deploy workflow works.

## What it tests

The default `prompts/initial.md` invokes the `container-check` skill, which runs shell commands to verify:

- The container runtime works (hostname, date, python version)
- Prompts are mounted at `/app/prompts/`
- Skills are mounted at `/app/skills/`
- Settings are mounted at `/app/config/`
- The agent can execute bash commands allowed by `config/settings.json`

On success, the agent prints `SMOKE_TEST_PASSED` as a sentinel value.

## Running the smoke test

### On OpenShift (full e2e)

```bash
# Uses the default prompts/ and skills/ content
make smoke-test
```

The script builds the image, pushes it, deploys to a dedicated namespace (`jira-janitor-janice-smoke-test`), triggers a job, waits for completion, and validates the pod logs.

Options:

```bash
# Skip build if image already exists
./scripts/smoke-test.sh --skip-build

# Keep the namespace for debugging
./scripts/smoke-test.sh --no-cleanup

# Override the image registry
IMAGE_REGISTRY=gitea-gitea.apps.okd1.timslab/tiwillia ./scripts/smoke-test.sh
```

### Locally (no cluster required)

```bash
make smoke-test-local
```

Runs the agent locally with `MAX_TURNS=5`. Requires API credentials in your environment.

## After you customize

Once you replace `prompts/initial.md` and `skills/` with your own content, `make smoke-test` still works. The script checks structural markers (agent start/finish, turn count, cost) that every agent run produces, plus any smoke-test-specific markers if present.

## Cost

Each smoke test run costs approximately $0.01-0.05 depending on the model. The prompt completes in 2-3 turns with `MAX_TURNS` capped at 5.
