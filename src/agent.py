#!/usr/bin/env python3
"""Jira Janitor Janice agent entrypoint. Loads prompts, skills, settings, and runs Claude."""

import asyncio
import json
import os
import shutil
import sys
from pathlib import Path

from claude_agent_sdk import AssistantMessage, ClaudeAgentOptions, ResultMessage, TextBlock, query

PROJECT_ROOT = Path(__file__).resolve().parent.parent
PROMPTS_DIR = Path(os.environ.get("PROMPTS_DIR", PROJECT_ROOT / "prompts"))
SKILLS_DIR = Path(os.environ.get("SKILLS_DIR", PROJECT_ROOT / "skills"))
CONFIG_DIR = Path(os.environ.get("CONFIG_DIR", PROJECT_ROOT / "config"))
CLAUDE_SKILLS_DIR = Path.home() / ".claude" / "skills"


def load_prompt(name: str, required: bool = False) -> str | None:
    path = PROMPTS_DIR / f"{name}.md"
    if path.exists():
        return path.read_text().strip()
    if required:
        print(f"FATAL: Required prompt file not found: {path}", file=sys.stderr)
        sys.exit(1)
    return None


def load_mcp_servers() -> dict | None:
    mcp_path = CONFIG_DIR / "mcp.json"
    if not mcp_path.exists():
        return None
    with open(mcp_path) as f:
        servers = json.load(f)
    for config in servers.values():
        if isinstance(config, dict) and "env" in config:
            config["env"] = {k: os.path.expandvars(v) if isinstance(v, str) else v for k, v in config["env"].items()}
    return servers


def install_skills() -> list[Path]:
    """Copy skills from SKILLS_DIR into ~/.claude/skills/ so the CLI discovers them.

    Each skill directory must contain a SKILL.md file.
    """
    if not SKILLS_DIR.exists():
        return []
    skill_dirs = [d for d in SKILLS_DIR.iterdir() if d.is_dir() and (d / "SKILL.md").exists()]
    if not skill_dirs:
        return []
    CLAUDE_SKILLS_DIR.mkdir(parents=True, exist_ok=True)
    for skill_dir in skill_dirs:
        dest = CLAUDE_SKILLS_DIR / skill_dir.name
        if not dest.exists():
            shutil.copytree(skill_dir, dest)
    return skill_dirs


def build_options() -> ClaudeAgentOptions:
    system_prompt = load_prompt("system")
    settings_path = CONFIG_DIR / "settings.json"

    skill_files = install_skills()

    max_turns = int(os.environ.get("MAX_TURNS", "50"))

    agent_env = {}
    provider_vars = [
        "ANTHROPIC_API_KEY",
        "CLAUDE_CODE_USE_BEDROCK",
        "AWS_REGION",
        "AWS_ACCESS_KEY_ID",
        "AWS_SECRET_ACCESS_KEY",
        "AWS_SESSION_TOKEN",
        "AWS_BEARER_TOKEN_BEDROCK",
        "CLAUDE_CODE_USE_VERTEX",
        "CLOUD_ML_REGION",
        "ANTHROPIC_VERTEX_PROJECT_ID",
        "GOOGLE_APPLICATION_CREDENTIALS",
        "ANTHROPIC_MODEL",
    ]
    task_vars = [
        "SANKEY_PROJECT_KEY",
        "SANKEY_ISSUE_TYPE",
        "SANKEY_MAX_ISSUES",
        "SANKEY_DRY_RUN",
    ]
    for var in provider_vars + task_vars:
        val = os.environ.get(var)
        if val:
            agent_env[var] = val

    model = os.environ.get("ANTHROPIC_MODEL")

    kwargs: dict = {
        "permission_mode": "default",
        "allowed_tools": ["Bash", "Read", "Write", "Edit", "Grep", "Glob", "Skill", "WebFetch", "WebSearch"],
        "max_turns": max_turns,
        "env": agent_env,
    }
    if model:
        kwargs["model"] = model
    if system_prompt:
        kwargs["system_prompt"] = system_prompt
    if settings_path.exists():
        kwargs["settings"] = str(settings_path)
    mcp_servers = load_mcp_servers()
    if mcp_servers:
        kwargs["mcp_servers"] = mcp_servers
    if skill_files:
        kwargs["skills"] = "all"

    return ClaudeAgentOptions(**kwargs)


def detect_provider() -> str:
    if os.environ.get("CLAUDE_CODE_USE_BEDROCK"):
        return "bedrock"
    if os.environ.get("CLAUDE_CODE_USE_VERTEX"):
        return "vertex"
    return "anthropic"


def validate_credentials() -> None:
    """Fail fast if required credentials are missing."""
    provider = detect_provider()
    if provider == "anthropic":
        if not os.environ.get("ANTHROPIC_API_KEY"):
            print("FATAL: ANTHROPIC_API_KEY is not set", file=sys.stderr)
            sys.exit(1)
    elif provider == "bedrock":
        missing = [v for v in ["AWS_REGION", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY"] if not os.environ.get(v)]
        if missing and not os.environ.get("AWS_BEARER_TOKEN_BEDROCK"):
            print(f"FATAL: Bedrock credentials missing: {', '.join(missing)}", file=sys.stderr)
            sys.exit(1)
    elif provider == "vertex":
        if not os.environ.get("ANTHROPIC_VERTEX_PROJECT_ID"):
            print("FATAL: ANTHROPIC_VERTEX_PROJECT_ID is not set", file=sys.stderr)
            sys.exit(1)
        # Support inline credentials via GCP_CREDENTIALS_JSON env var
        if os.environ.get("GCP_CREDENTIALS_JSON") and not os.environ.get("GOOGLE_APPLICATION_CREDENTIALS"):
            creds_path = Path("/tmp/gcp-credentials.json")
            creds_path.write_text(os.environ["GCP_CREDENTIALS_JSON"])
            os.environ["GOOGLE_APPLICATION_CREDENTIALS"] = str(creds_path)
        if not os.environ.get("GOOGLE_APPLICATION_CREDENTIALS"):
            print("FATAL: Set GOOGLE_APPLICATION_CREDENTIALS or GCP_CREDENTIALS_JSON", file=sys.stderr)
            sys.exit(1)
        creds_path = Path(os.environ["GOOGLE_APPLICATION_CREDENTIALS"])
        if not creds_path.exists():
            print(f"FATAL: Credentials file not found: {creds_path}", file=sys.stderr)
            sys.exit(1)


async def run():
    validate_credentials()
    initial_prompt = load_prompt("initial", required=True)
    assert initial_prompt is not None
    options = build_options()

    print("--- Agent starting ---")
    print(f"Provider: {detect_provider()}")
    print(f"Model: {options.model or 'default'}")
    print(f"Max turns: {options.max_turns}")
    skill_names = (
        [d.name for d in SKILLS_DIR.iterdir() if d.is_dir() and (d / "SKILL.md").exists()]
        if SKILLS_DIR.exists()
        else []
    )
    print(f"Skills: {skill_names if skill_names else 'none'}")
    print(f"MCP: {'configured' if options.mcp_servers else 'none'}")
    print("---")

    async for message in query(prompt=initial_prompt, options=options):
        if isinstance(message, AssistantMessage):
            for block in message.content:
                if isinstance(block, TextBlock):
                    print(block.text)
        elif isinstance(message, ResultMessage):
            print("\n--- Agent finished ---")
            print(f"Turns: {message.num_turns}")
            print(f"Duration: {message.duration_ms}ms")
            print(f"Cost: ${message.total_cost_usd:.4f}")
            if message.is_error:
                print(f"Errors: {message.errors}")
                sys.exit(1)


def main():
    asyncio.run(run())


if __name__ == "__main__":
    main()
