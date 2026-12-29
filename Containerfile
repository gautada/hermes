ARG DEBIAN_VERSION=13.8
ARG NODE_VERSION=26.14.0
ARG UV_IMAGE=ghcr.io/astral-sh/uv:latest
ARG TIRITH_VERSION=0.5.0
# hadolint ignore=DL3006
FROM ${UV_IMAGE} AS uv

FROM docker.io/gautada/node:${NODE_VERSION} as build

# gautada/node ends with USER ryan (non-root); switch to root for package
# installs and build steps.
# hadolint ignore=DL3002
USER root

ENV UV_PYTHON_INSTALL_DIR=/opt/python

RUN printf 'Acquire::Retries "3";\nAcquire::http::Timeout "15";\nAcquire::https::Timeout "15";\n' \
      > /etc/apt/apt.conf.d/99-retry \
 && apt-get update \
 && apt-get install --yes --no-install-recommends \
      build-essential \
      cmake \
      git \
      libffi-dev \
      libolm-dev \
      openssh-client \
      python-is-python3 \
      python3 \
      python3-dev \
      python3-venv \
 && apt-get upgrade --yes \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*

# ╭――――――――――――――――――╮
# │ UV               │
# ╰――――――――――――――――――╯
# uv is the one dependency manager this image is opinionated about. It ships
# as a single static binary, so pulling it in costs almost nothing in image
# size and needs no compiler toolchain.
COPY --from=uv /uv /uvx /usr/local/bin/

ARG HERMES_REPOSITORY=https://github.com/nousresearch/hermes-agent.git
ARG HERMES_VERSION=0.23.6
WORKDIR /opt
RUN git clone --branch "v${HERMES_VERSION}" "${HERMES_REPOSITORY}" hermes
WORKDIR /opt/hermes
ARG PYTHON_VERSION=3.14
RUN git submodule update --init --recursive \
 && uv python install "${PYTHON_VERSION}" \
 && uv sync --frozen --no-install-project --python "${PYTHON_VERSION}" \
       --extra all --extra messaging --extra anthropic \
       --extra matrix \
 && uv pip install --no-cache-dir --no-deps -e .

# ╭――――――――――――――――――╮
# │ WEB & TUI        │
# ╰――――――――――――――――――╯
# Build the web dashboard and TUI (terminal chat) frontends so the runtime
# image can serve them without a build step or pnpm/Node dev toolchain.
#   web  -> hermes_cli/web_dist/   (Vite/Rolldown SPA)
#   TUI  -> hermes_cli/tui_dist/   (esbuild Node bundle, entry.js)
# pnpm ships in gautada/node; pin the version the lockfile expects.
# hadolint ignore=DL3016
RUN corepack prepare pnpm@12.15.0 --activate \
 && pnpm install --frozen-lockfile --filter web... --filter hermes-tui... \
 && HERMES_WEB_BUILD_LIGHT=1 pnpm --dir web run build \
 && pnpm --dir ui-tui run build \
 && mkdir -p hermes_cli/tui_dist \
 && cp -r ui-tui/dist/. hermes_cli/tui_dist/ \
 && printf '{"type":"module"}\n' > hermes_cli/tui_dist/package.json \
 && test -f hermes_cli/tui_dist/entry.js

# Clean up source, caches, and dev artifacts — keep hermes_cli/{web,tui}_dist/.
RUN rm -rf .cache .git /opt/hermes/tests-js \
 && rm -rf /opt/hermes/web /opt/hermes/tests /opt/hermes/docs \
 && rm -rf /opt/hermes/node_modules /opt/hermes/apps \
 && rm -rf /opt/hermes/ui-tui /opt/hermes/scripts \
 && (find /opt/python /opt/hermes/.venv -type d -name __pycache__ -exec rm -rf {} + 2>/dev/null || true) \
 && (find /opt/python /opt/hermes/.venv -type d \( -name tests -o -name test \) -exec rm -rf {} + 2>/dev/null || true) \
 && (find /opt/python /opt/hermes/.venv -name "*.pyc" -delete 2>/dev/null || true) \
 && (find /opt/python /opt/hermes/.venv -name "*.pyi" -delete 2>/dev/null || true)

# ╭――――――――――――――――――╮
# │ TIRITH           │
# ╰――――――――――――――――――╯
# Build tirith from source to support any architecture without pre-built
# binaries. Source: https://github.com/sheeki03/tirith
# Requires the Rust toolchain; installed via rustup, then removed after the
# build to keep the layer lean.
ARG TIRITH_VERSION
ARG TIRITH_REPOSITORY=https://github.com/sheeki03/tirith.git
# hadolint ignore=DL3008
RUN apt-get update \
 && apt-get install --yes --no-install-recommends pkg-config libssl-dev \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*
ENV RUSTUP_HOME=/opt/rustup \
    CARGO_HOME=/opt/cargo \
    PATH="/opt/cargo/bin:${PATH}"
# hadolint ignore=DL3003
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
      | sh -s -- -y --default-toolchain stable --profile minimal \
 && git clone --branch "v${TIRITH_VERSION}" --depth 1 \
      "${TIRITH_REPOSITORY}" /tmp/tirith-src \
 && cd /tmp/tirith-src \
 && cargo build --release --bin tirith --bin tirith-package-approval-authority \
 && install -m 0755 target/release/tirith /usr/local/bin/tirith \
 && install -m 0755 target/release/tirith-package-approval-authority \
      /usr/local/bin/tirith-package-approval-authority \
 && tirith --version \
 && rm -rf /tmp/tirith-src "${RUSTUP_HOME}" "${CARGO_HOME}" \
 && apt-get purge --yes --auto-remove pkg-config libssl-dev

# ╭――――――――――――――――――――――――――――╮
# │ FINAL                      │
# ╰――――――――――――――――――――――――――――╯
# Runtime image: gateway (port from config.yaml, default 8642) and the web
# dashboard (port 9119) with pre-built frontend assets from the build stage.
# Based on gautada/node so Node.js is available at runtime for the dashboard's
# terminal chat (Ink TUI). The gateway bind address is set in
# ~/.hermes/config.yaml, supplied by the downstream agent container.
FROM docker.io/gautada/node:${NODE_VERSION} as final

# gautada/node sets USER ryan (non-root); switch to root for package
# installs, user creation, and service setup.
USER root

# Carry the build-time version into runtime so container-version can report it.
ARG HERMES_VERSION
ENV HERMES_VERSION=${HERMES_VERSION}

LABEL org.opencontainers.image.title="hermes"
LABEL org.opencontainers.image.description="Hermes Agent on the gautada Debian base image"
LABEL org.opencontainers.image.source="https://github.com/gautada/hermes"
LABEL org.opencontainers.image.licenses="MIT"

ENV DEBIAN_FRONTEND=noninteractive \
    HERMES_WRITE_SAFE_ROOT=/home/hermes/.hermes \
    HERMES_DISABLE_LAZY_INSTALLS=1 \
    HERMES_NODE=/usr/bin/node \
    PLAYWRIGHT_BROWSERS_PATH=/opt/hermes/.playwright \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PATH=/opt/hermes/.venv/bin:/usr/local/bin:/usr/bin:/bin

# Runtime-only packages: git + openssh-client (git/skills/project tools),
# procps (terminal, process tools), ripgrep (file search). Node.js comes
# from the gautada/node base image; the copied .venv brings its own
# self-contained Python interpreter.
RUN printf 'Acquire::Retries "3";\nAcquire::http::Timeout "15";\nAcquire::https::Timeout "15";\n' \
      > /etc/apt/apt.conf.d/99-retry \
 && apt-get update \
 && apt-get --yes --no-install-recommends upgrade \
 && apt-get install --yes --no-install-recommends \
      procps ripgrep zlib1g git jq sqlite3 \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*
# ATG removed ffmpeg

# ╭――――――――――――――――――――╮
# │ USER               │
# ╰――――――――――――――――――――╯
# Rename the gautada/node user (ryan) to hermes. Follows the same pattern
# as other gautada containers.
ARG OLDUSER=ryan
ARG USER=hermes
RUN /usr/sbin/usermod -l $USER $OLDUSER \
 && /usr/sbin/usermod -d /home/$USER -m $USER \
 && /usr/sbin/groupmod -n $USER $OLDUSER \
 && /bin/echo "$USER:$USER" | /usr/sbin/chpasswd \
 && mv /etc/crontab.$OLDUSER /etc/crontab.$USER \
 && crontab -u $USER /etc/crontab.$USER \
 && ln -fsv /mnt/volumes/data /home/${USER}/.hermes

COPY --from=build /opt/python /opt/python
COPY --from=build --chown=hermes:hermes /opt/hermes /opt/hermes
# Protect that everything is working
RUN /opt/hermes/.venv/bin/python --version \
 && /opt/hermes/.venv/bin/hermes --help >/dev/null

# ╭――――――――――――――――――╮
# │ VERSION          │
# ╰――――――――――――――――――╯
# Override the base image's Debian version reporter with the application
# version expected by the container version and health mechanisms.
COPY usr/bin/container-version /usr/bin/container-version
COPY usr/bin/hermes-backup /usr/bin/hermes-backup
COPY usr/bin/container-sqlite3-backup /usr/bin/container-sqlite3-backup
RUN chmod 0755 /usr/bin/container-version \
              /usr/bin/hermes-backup \
              /usr/bin/container-sqlite3-backup
COPY etc/crontab.hermes /etc/crontab.hermes
RUN crontab -u $USER /etc/crontab.$USER 

# ╭――――――――――――――――――╮
# │ CONTRACT         │
# ╰――――――――――――――――――╯
# Verify the gautada base-image contract (inherited via gautada/node):
# /usr/bin/container-test  — symlink to container-health (inherited)
# /usr/bin/container-version — overridden above with hermes version
RUN test -x /usr/bin/container-test \
 && test -x /usr/bin/container-version

# ╭――――――――――――――――――╮
# │ SERVICES         │
# ╰――――――――――――――――――╯
# Two s6-supervised services, both shipped in a "down" state by default.
# The `down` file prevents s6 from starting the service at boot. Downstream
# agent Containerfiles remove the `down` file for the services they need:
#   RUN rm /etc/services.d/gateway/down
#   RUN rm /etc/services.d/dashboard/down
#
#   gateway   — messaging gateway (port configured in config.yaml, default 8642)
#   dashboard — full web dashboard with admin UI and embedded chat (port 9119)
COPY etc/services.d/gateway/run /etc/services.d/gateway/run
COPY etc/services.d/gateway/down /etc/services.d/gateway/down
COPY etc/services.d/dashboard/run /etc/services.d/dashboard/run
COPY etc/services.d/dashboard/down /etc/services.d/dashboard/down
RUN chmod 0755 /etc/services.d/gateway/run /etc/services.d/dashboard/run \
 && chown -R ${USER}:${USER} /etc/services.d/gateway /etc/services.d/dashboard

# ╭――――――――――――――――――╮
# │ PAPERCLIP        │
# ╰――――――――――――――――――╯
# Paperclip API wrapper and default tirith security policy for agent
# coordination. pcp-api.sh handles both heartbeat (env-injected keys) and
# interactive (file-based keys) modes without triggering Tirith's subshell
# detection. The tirith policy is the ai-agent-heavy template with the
# hermes-specific analysis_incomplete override.
COPY _local/bin/pcp-api.sh /home/${USER}/.local/bin/pcp-api.sh
RUN chmod 0755 /home/${USER}/.local/bin/pcp-api.sh
RUN mkdir -p /home/${USER}/.config/tirith \
 && ln -fsv /etc/tirith/policy.yaml /home/${USER}/.config/tirith/policy.yaml \
 && chown -R ${USER}:${USER} /home/${USER}/.config/tirith
# Tirith policy and rule validation is handled at runtime by the health.d
# drop-in script (etc/health.d/tirith-check), exercised by container-test
# in the CI test stage.

# EXPOSE 9119/tcp 8645/tcp
WORKDIR /home/hermes/.hermes
RUN mkdir -p /home/${USER}/.local/bin \
 && ln -fsv /opt/hermes/.venv/bin/hermes /home/${USER}/.local/bin/hermes \
 && chown ${USER}:${USER} -R /opt/hermes /home/${USER} /mnt/volumes/data
ENV PATH="/home/${USER}/.local/bin:${PATH}"

# ╭──────────────────────────╮
# │ TIRITH                   │
# ╰──────────────────────────╯
# Copy the tirith binary built from source in the build stage. Placed on PATH so
# Hermes finds it with the default security.tirith_path ("tirith").
# COPY the default policy into the image so tirith works out of the box
# (including CI).  At runtime a volume mount at /mnt/volumes/configuration
# can overlay /etc/tirith/policy.yaml via the cont-init.d symlink pattern.
COPY mnt/configuration/policy.yaml /etc/tirith/policy.yaml
COPY --from=build /usr/local/bin/tirith /usr/local/bin/tirith
COPY --from=build /usr/local/bin/tirith-package-approval-authority \
                  /usr/local/bin/tirith-package-approval-authority
# Materialize shell hooks, seed the threat database, and wire Claude Code.
# HOME is set to the hermes user's home so XDG paths resolve correctly
# while the build remains as root throughout (required for s6-svscan).
#
# NOTE on the shell hook: it relies on preexec and does NOT intercept
# non-interactive `zsh -c` invocations. Agent harness tool calls are not
# covered by this hook. What protects an agent is a harness-side pre-tool
# hook (e.g. tirith setup claude-code), not the shell hook.
#
# Install zsh shell hook — base image shell is zsh (from gautada/debian).
# tirith init materializes hook library files and prints a source line.
RUN HOME=/home/${USER} tirith init --shell zsh --quiet 2>/dev/null || true \
 && INIT_LINE="$(HOME=/home/${USER} tirith init --shell zsh 2>/dev/null || true)" \
 && if [ -n "$INIT_LINE" ]; then \
      mkdir -p /home/${USER}/.zshenv.d; \
      echo "$INIT_LINE" > /home/${USER}/.zshenv.d/tirith.zsh; \
    fi
# Claude Code hook: write ~/.claude/hooks/tirith-check.py and register the
# PreToolUse hook + MCP server in ~/.claude/settings.json. Inert today
# (Claude Code is not installed in this image) but ready when one runs in
# these containers. The hook is coupled to /opt/hermes/.venv/bin/python3 —
# if that venv path moves, the hook fails closed.
RUN HOME=/home/${USER} tirith setup claude-code --with-mcp --scope user 2>/dev/null || true
# Final doctor check.
RUN HOME=/home/${USER} tirith doctor --quick 2>/dev/null || true

# ╭────────────────────╮
# │ HEALTH             │
# ╰────────────────────╯
# Tirith runtime validation via the gautada/debian health.d drop-in
# framework. Exercised by container-test in the CI test stage.
COPY etc/health.d/tirith-check /etc/health.d/tirith-check
RUN chmod 0755 /etc/health.d/tirith-check \
 && chown ${USER}:${USER} -R /home/${USER}

ENV HERMES_WRITE_SAFE_ROOT=/home/${USER}/.hermes

EXPOSE 9119
WORKDIR /home/hermes
# hadolint ignore=DL3002
USER $USER
