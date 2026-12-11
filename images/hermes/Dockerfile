# syntax=docker/dockerfile:1
#
# Hermes Agent (NousResearch/hermes-agent), packaged as an NVIDIA OpenShell sandbox image.
#
#   podman build --platform linux/amd64 -t localhost/hermes:1.0.2 images/hermes   (from the repo root)
#   openshell sandbox create --from ghcr.io/stephenl03/hermes:1.0.2 --provider studio -- hermes
#   Telegram gateway (always-on): README.md "Telegram gateway".
#
# No credentials are baked in. The default model is the Mac Studio llama-server; its
# key comes from the OpenShell `studio` provider at runtime (README.md).
#
# Same conventions as images/pi: OpenShell custom-image contract (non-root USER,
# workspace = HOME = /sandbox, UID/GID 10001, CMD replaced by the supervisor,
# /sandbox seeded ONCE from the image). Hermes itself lives in /opt so image
# upgrades reach existing sandboxes; only its state (HERMES_HOME) is in /sandbox.

# Ubuntu 24.04 (OpenShell's default sandbox base), pinned to the OCI index digest.
ARG BASE_IMAGE=nvcr.io/nvidia/base/ubuntu:24.04@sha256:d9461f428eea54e553add3a5158a0f245c6e1ea73efc59fff8e98e3d4a38e378

# ---------------------------------------------------------------------------
# fetch: Claude Code and Codex binaries, verified here so gnupg and the
# downloads stay out of the final image.
# ---------------------------------------------------------------------------
FROM ${BASE_IMAGE} AS fetch

# Claude Code native binary, same verification as images/claude-code: the release
# manifest is signed with Anthropic's key (fingerprint pinned) and pins the checksum.
ARG CLAUDE_CODE_VERSION=2.1.330
ARG CLAUDE_CODE_SHA256=f390eaa0814e6a1bff74cbb47acb74cb9c89d30ced809fe0af5af00c7bfe8ebb
ARG CLAUDE_SIGNING_KEY_FPR=31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE
ARG CLAUDE_RELEASES=https://downloads.claude.ai/claude-code-releases
# Codex static musl binary from the GitHub release; checksum = the release asset digest.
ARG CODEX_VERSION=0.172.0
ARG CODEX_SHA256=a2342a8f7f68f088be30620ccfe9cb84162c93a6b56177855961cda3ed6be392

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl gnupg jq \
 && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    export GNUPGHOME="$(mktemp -d)"; \
    cd /tmp; \
    curl -fsSLo claude-code.asc https://downloads.claude.ai/keys/claude-code.asc; \
    gpg --batch --import claude-code.asc; \
    gpg --batch --with-colons --fingerprint | grep -q "^fpr:::::::::${CLAUDE_SIGNING_KEY_FPR}:"; \
    curl -fsSLo manifest.json     "${CLAUDE_RELEASES}/${CLAUDE_CODE_VERSION}/manifest.json"; \
    curl -fsSLo manifest.json.sig "${CLAUDE_RELEASES}/${CLAUDE_CODE_VERSION}/manifest.json.sig"; \
    gpg --batch --status-fd 1 --verify manifest.json.sig manifest.json \
      | grep -Eq "^\[GNUPG:\] VALIDSIG .*${CLAUDE_SIGNING_KEY_FPR}( |\$)"; \
    test "$(jq -r '.version' manifest.json)" = "${CLAUDE_CODE_VERSION}"; \
    test "$(jq -r '.platforms["linux-x64"].checksum' manifest.json)" = "${CLAUDE_CODE_SHA256}"; \
    curl -fsSLo claude "${CLAUDE_RELEASES}/${CLAUDE_CODE_VERSION}/linux-x64/claude"; \
    echo "${CLAUDE_CODE_SHA256}  claude" | sha256sum -c -; \
    install -m 0755 claude /claude; \
    rm -rf "${GNUPGHOME}" /tmp/claude /tmp/manifest.json* /tmp/claude-code.asc

RUN set -eux; \
    cd /tmp; \
    curl -fsSLo codex.tar.gz "https://github.com/openai/codex/releases/download/rust-v${CODEX_VERSION}/codex-x86_64-unknown-linux-musl.tar.gz"; \
    echo "${CODEX_SHA256}  codex.tar.gz" | sha256sum -c -; \
    tar -xzf codex.tar.gz --no-same-owner; \
    install -m 0755 codex-x86_64-unknown-linux-musl /codex; \
    rm -f codex.tar.gz codex-x86_64-unknown-linux-musl

# ---------------------------------------------------------------------------
# final image
# ---------------------------------------------------------------------------
FROM ${BASE_IMAGE}

ARG CLAUDE_CODE_VERSION=2.1.330
ARG CODEX_VERSION=0.172.0
ARG GH_VERSION=2.107.0
# uv and CPython pins match hermes-agent v1.0.2 pm/lock.json (linux-x64; unchanged since v0.23.5).
ARG UV_VERSION=0.13.5
ARG UV_SHA256=f68d291c75783122dad58ab77def0e13f3233f358731db5d6d7e8715603b928f
ARG PYTHON_VERSION=3.14.9
# Release tag and the commit it must resolve to.
ARG HERMES_VERSION=1.0.2
ARG HERMES_COMMIT=750c82d8c6ea29fe0d431cd71d4baef86692eb64
# pty is an empty marker extra (ptyprocess is a core dep); mcp adds MCP client support;
# telegram adds python-telegram-bot for the Telegram gateway (Hermes would otherwise try to
# lazy-install it into the read-only /opt venv at first use).
ARG HERMES_EXTRAS="pty mcp telegram"
ARG SANDBOX_UID=10001
ARG SANDBOX_GID=10001

ENV DEBIAN_FRONTEND=noninteractive

# Base tools as in images/pi, plus python3/python3-venv for scripts the agent writes
# and runs, and tmux for Hermes's terminal tool.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl git jq ripgrep fd-find xz-utils less openssh-client rsync \
      iproute2 procps openssh-sftp-server \
      python3 python3-venv tmux \
 && ln -s /usr/bin/fdfind /usr/local/bin/fd \
 && rm -rf /var/lib/apt/lists/*

# GitHub CLI from the official apt repo, pinned version.
RUN curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
      -o /usr/share/keyrings/githubcli-archive-keyring.gpg \
 && chmod 644 /usr/share/keyrings/githubcli-archive-keyring.gpg \
 && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      > /etc/apt/sources.list.d/github-cli.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends gh=${GH_VERSION} \
 && rm -rf /var/lib/apt/lists/*

# uv from the GitHub release, checksum-verified.
RUN set -eux; \
    tarball="uv-x86_64-unknown-linux-gnu.tar.gz"; \
    curl -fsSLo "/tmp/${tarball}" "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/${tarball}"; \
    echo "${UV_SHA256}  /tmp/${tarball}" | sha256sum -c -; \
    tar -xzf "/tmp/${tarball}" -C /usr/local/bin --strip-components=1 --no-same-owner; \
    rm -f "/tmp/${tarball}"; \
    uv --version

# CPython (python-build-standalone, hash-checked by uv) in /opt/uv-python, and the
# Hermes venv in /opt/hermes/.venv from the release's uv.lock (--frozen, no dev group).
# The checkout must match HERMES_COMMIT; .git is then removed, which also turns off
# Hermes's git-based self-update checks. Without .git Hermes reads its version from
# install-stamp.json, written with Hermes's own scripts/write_install_stamp.py
# (updateMechanism external = the image owns updates).
ENV UV_PYTHON_INSTALL_DIR=/opt/uv-python \
    UV_PYTHON_PREFERENCE=only-managed \
    UV_LINK_MODE=copy \
    UV_COMPILE_BYTECODE=1
RUN set -eux; \
    git clone --quiet --depth 1 --branch "v${HERMES_VERSION}" \
      https://github.com/NousResearch/hermes-agent.git /opt/hermes; \
    test "$(git -C /opt/hermes rev-parse HEAD)" = "${HERMES_COMMIT}"; \
    rm -rf /opt/hermes/.git; \
    uv python install "${PYTHON_VERSION}"; \
    cd /opt/hermes; \
    extras=""; for e in ${HERMES_EXTRAS}; do extras="${extras} --extra ${e}"; done; \
    UV_CACHE_DIR=/tmp/uv-cache uv sync --frozen --no-dev --python "${PYTHON_VERSION}" ${extras}; \
    rm -rf /tmp/uv-cache; \
    /opt/hermes/.venv/bin/python -I scripts/write_install_stamp.py --output /opt/hermes/install-stamp.json \
      --commit "${HERMES_COMMIT}" --base-version "${HERMES_VERSION}" --distance 0 \
      --source ci --update-mechanism external; \
    ln -s /opt/hermes/.venv/bin/hermes /usr/local/bin/hermes; \
    chmod -R a+rX,go-w /opt/hermes /opt/uv-python; \
    /opt/hermes/.venv/bin/python --version; \
    HERMES_HOME=/tmp/hermes-build-home hermes --version | tee /tmp/hermes-version; \
    grep -q "v${HERMES_VERSION} " /tmp/hermes-version; \
    rm -rf /tmp/hermes-build-home /tmp/hermes-version

# Local patches to the Hermes checkout (see each file's docstring).
COPY patches/ /tmp/hermes-patches/
RUN /opt/hermes/.venv/bin/python -I /tmp/hermes-patches/telegram_file_token.py \
      /opt/hermes/plugins/platforms/telegram/adapter.py \
 && /opt/hermes/.venv/bin/python -I -m py_compile /opt/hermes/plugins/platforms/telegram/adapter.py \
 && rm -rf /tmp/hermes-patches

# Runtime user matching OpenShell's Kubernetes default identity. HOME = /sandbox
# (the only writable tree besides /tmp under the OpenShell filesystem policy).
RUN groupadd --gid "${SANDBOX_GID}" sandbox \
 && useradd --uid "${SANDBOX_UID}" --gid sandbox --home-dir /sandbox --no-create-home \
      --shell /bin/bash sandbox \
 && install -d -o sandbox -g sandbox -m 0775 /sandbox

COPY config/gitconfig /etc/gitconfig
COPY config/policy.yaml /etc/openshell/policy.yaml

# Coding agents Hermes drives through its bundled claude-code / codex skills (terminal tool).
# claude at /usr/local/bin/claude, the path the claude-code-oauth provider profile allows
# (images/claude-code/providers/claude-code-oauth.yaml). Codex: the real binary is
# /opt/codex/bin/codex (the path providers/codex.yaml allows); /usr/local/bin/codex is a
# launcher that writes the gateway-managed auth.json first (bin/codex).
COPY --from=fetch /claude /usr/local/bin/claude
COPY --from=fetch /codex /opt/codex/bin/codex
COPY bin/codex /usr/local/bin/codex

# HERMES_TELEGRAM_DISABLE_FALLBACK_IPS: skip Hermes's DNS-over-HTTPS discovery of
# api.telegram.org fallback IPs (dns.google / cloudflare-dns.com, blocked by the policy); in
# OpenShell all traffic goes through the sandbox proxy, which resolves api.telegram.org itself.
ENV HOME=/sandbox \
    HERMES_HOME=/sandbox/.hermes \
    HERMES_TELEGRAM_DISABLE_FALLBACK_IPS=true \
    DISABLE_AUTOUPDATER=1 \
    DISABLE_UPDATES=1 \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
    DISABLE_TELEMETRY=1 \
    DISABLE_ERROR_REPORTING=1 \
    DISABLE_INSTALLATION_CHECKS=1 \
    PATH=/usr/local/bin:/usr/local/sbin:/usr/bin:/usr/sbin:/bin:/sbin

USER sandbox:sandbox
WORKDIR /sandbox

COPY --chown=sandbox:sandbox config/config.yaml /sandbox/.hermes/config.yaml
RUN claude --version \
 && codex --version \
 && rm -rf /sandbox/.claude /sandbox/.claude.json /sandbox/.codex /sandbox/.cache \
 && mkdir -p /sandbox/work \
 && test ! -e /sandbox/.hermes/.env \
 && test ! -e /sandbox/.hermes/auth.json \
 && printf 'export PATH="/usr/local/bin:/usr/bin:/bin"\nexport PS1="\\u@\\h:\\w\\$ "\n' > /sandbox/.bashrc \
 && printf '[ -f ~/.bashrc ] && . ~/.bashrc\n' > /sandbox/.profile \
 && chmod -R g+rwX /sandbox

LABEL org.opencontainers.image.title="hermes" \
      org.opencontainers.image.description="Hermes Agent ${HERMES_VERSION} (NousResearch) for NVIDIA OpenShell" \
      org.opencontainers.image.source="https://github.com/stephenl03/openshell-containers" \
      org.opencontainers.image.url="https://github.com/stephenl03/openshell-containers/tree/main/images/hermes" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${HERMES_VERSION}" \
      io.hermes.version="${HERMES_VERSION}" \
      io.hermes.commit="${HERMES_COMMIT}" \
      io.claude-code.version="${CLAUDE_CODE_VERSION}" \
      io.codex.version="${CODEX_VERSION}"

# OpenShell replaces this with its supervisor; pass `-- hermes` at sandbox create.
CMD ["/bin/bash"]
