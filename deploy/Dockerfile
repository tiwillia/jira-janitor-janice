FROM registry.access.redhat.com/ubi9/python-312:latest AS base

# UBI9 python-312 ships Python 3.12, Node.js 22, git, curl, and ca-certificates.
# Default WORKDIR is /opt/app-root/src, owned by UID 1001 (default user).
# We use this default rather than creating /app to avoid permission issues.

# Install system dependencies and Claude Code CLI (requires root)
USER 0
RUN dnf install -y jq && dnf clean all && \
    npm install -g @anthropic-ai/claude-code
USER 1001

# Install uv
COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

# Pre-install mcp-atlassian so it's available at runtime without network
RUN uv tool install mcp-atlassian

# Install Python dependencies (cached layer)
COPY pyproject.toml uv.lock ./
ENV PYTHONUNBUFFERED=1
RUN uv sync --frozen --no-install-project

# Copy application
COPY src/ ./src/
COPY prompts/ ./prompts/
COPY skills/ ./skills/
COPY config/ ./config/

# Set up Claude Code directories (must be writable at runtime for session state)
RUN mkdir -p .claude/skills .claude/session-env .claude/sessions .claude/statsig .work && \
    cp -r skills/*/ .claude/skills/ 2>/dev/null || true && \
    chmod -R g+w .claude .work

ENV PROMPTS_DIR=/opt/app-root/src/prompts \
    SKILLS_DIR=/opt/app-root/src/skills \
    CONFIG_DIR=/opt/app-root/src/config \
    PATH="/opt/app-root/src/.venv/bin:$PATH"

ENTRYPOINT ["python", "-m", "src.agent"]
