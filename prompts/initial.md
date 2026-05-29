# Sankey Activity Type Classifier

Classify unclassified Jira issues into Red Hat Sankey Activity Type categories.

## Task

Use the `/categorize-activity-types` skill in batch mode to find and classify Jira issues that do not have an Activity Type set.

Run the skill with the following parameters derived from environment variables:

```
/categorize-activity-types Classify ${SANKEY_PROJECT_KEY} ${SANKEY_ISSUE_TYPE}s without activity types. Process at most ${SANKEY_MAX_ISSUES} issues.
```

Environment variable defaults:
- `SANKEY_PROJECT_KEY` — Jira project key (e.g., `ROSAENG`). **Required.**
- `SANKEY_ISSUE_TYPE` — Issue type to classify (default: `Epic`)
- `SANKEY_MAX_ISSUES` — Maximum issues to process per run (default: `50`)
- `SANKEY_DRY_RUN` — When `true`, classify and generate artifacts but do NOT update Jira (default: `true`)

## Overrides

- **No interactive prompts.** Do not use AskUserQuestion or wait for user input.
- **Dry run mode**: When `SANKEY_DRY_RUN` is `true`, skip Phase 4 (Apply Updates) entirely. Classify issues and generate the report and classifications.json showing what WOULD be set, but do not call `jira_update_issue`. When `false`, apply updates immediately without asking for confirmation.
- **Error handling**: Log errors and continue processing remaining issues.
- **Jira access**: Use MCP Jira tools (`mcp__mcp-atlassian__*`) for ALL Jira operations. Do NOT use Bash, curl, acli, or any other method to access Jira.
- **Artifacts**: Save `classifications.json` and `report.md` to the `.work/activity-type-classifier/` directory.
