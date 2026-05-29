---
name: container-check
description: Verify the container environment is set up correctly
---

# container-check

Perform a container environment check and report the results in this exact format:

```
HOSTNAME: <output of: echo $HOSTNAME>
DATE: <output of: date -u +%Y-%m-%dT%H:%M:%SZ>
PYTHON: <output of: python3 --version>
WORKDIR: <output of: pwd>
PROMPT_FILE: <first line of the file at $PROMPTS_DIR/initial.md, or prompts/initial.md if $PROMPTS_DIR is unset>
SKILLS_COUNT: <number of directories in $SKILLS_DIR, or skills/ if $SKILLS_DIR is unset>
SETTINGS_EXISTS: <true if $CONFIG_DIR/settings.json exists (or config/settings.json if $CONFIG_DIR is unset), false otherwise>
```

Use the Bash tool with `echo`, `date`, `python3`, `pwd`, `cat`, `head`, and `ls` commands to gather this information. These commands are pre-approved in the agent's settings.

Report each field on its own line in the exact `KEY: value` format shown above. Do not add commentary between the fields.
