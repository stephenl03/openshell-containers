# hermes

[Hermes Agent](https://github.com/NousResearch/hermes-agent) v1.0.2 (Nous Research), packaged as
an NVIDIA OpenShell sandbox image for the k3s (amd64) cluster. It is preconfigured to use the Mac
Studio llama-server (`qwen`) through the OpenShell `studio` provider. The image holds no
credentials.

Image: `ghcr.io/stephenl03/hermes` (tags `1.0.2`, `sha-<short>`, `latest`), built and pushed by
[`.github/workflows/build.yml`](../../.github/workflows/build.yml). The version tag comes from
[`VERSION`](VERSION); bump it together with `HERMES_VERSION` and `HERMES_COMMIT` in the Dockerfile.
Image-only changes (same Hermes) add a revision suffix, e.g. `1.0.2-1`; the smoke test strips it
before comparing with `hermes --version`.

| Component | Version / pin |
|---|---|
| Base | `nvcr.io/nvidia/base/ubuntu:24.04@sha256:d9461f42…e378` (OCI index) |
| Hermes Agent | tag `v1.0.2`, must resolve to commit `750c82d8c6ea…`; `uv sync --frozen --no-dev --extra pty --extra mcp --extra telegram` from the release's `uv.lock` |
| Python (Hermes) | CPython 3.14.9 (python-build-standalone via `uv python install`) in `/opt/uv-python` |
| uv | 0.13.5, GitHub release tarball, sha256-checked (same pins as Hermes's `pm/lock.json`, unchanged from v0.23.5 to v1.0.2) |
| Python (agent scripts) | Ubuntu `python3` 3.12 + `python3-venv` |
| gh | 2.107.0 (official cli.github.com apt repo; the repo keeps only the latest version) |
| Other tools | git, curl, jq, ripgrep, fd, less, tmux, openssh-client, iproute2, procps, openssh-sftp-server |
| User | `sandbox`, UID/GID 10001, HOME=`/sandbox`, `HERMES_HOME=/sandbox/.hermes` |

Not included: Chromium (browser tools), the Node.js TUI (`hermes --tui`), the web dashboard and
messaging-gateway extras. The default `hermes` interface is the classic prompt_toolkit REPL, which
needs no Node.

## Build locally (rootless podman)

```bash
# from the repo root
podman build --platform linux/amd64 -t localhost/hermes:1.0.2 images/hermes
CONTAINER_ENGINE=podman scripts/smoke-test.sh hermes localhost/hermes:1.0.2
```

## Layout and OpenShell notes

- Hermes code and its venv are in `/opt/hermes` (`/opt/hermes/.venv`, editable install of the
  release checkout, `.git` removed), CPython in `/opt/uv-python`, `hermes` symlinked into
  `/usr/local/bin`. All of `/opt` is read-only under the policy and comes from the image on every
  start, so a new image upgrades Hermes in existing sandboxes.
- **`/sandbox` is a PVC filled from the image only the first time a sandbox starts.** That covers
  `HERMES_HOME=/sandbox/.hermes` (config, sessions, memories, skills) and `/sandbox/work`. Changes to
  `config/config.yaml` only reach new sandboxes.
- `config/config.yaml` (seeded to `/sandbox/.hermes/config.yaml`):
  - `model`: `provider: custom`, `base_url: http://172.16.10.56:8000/v1`, `default: qwen`,
    `api_key: ${OPENAI_API_KEY}`, `context_length: 65536`
  - `terminal`: local backend, cwd `/sandbox`, `home_mode: real` (tools see `HOME=/sandbox`)
  - `agent.disabled_toolsets: [image_gen, tts]`; `browser.allow_private_urls: true` (remote Kasm Chrome, see below); `updates.check: false`;
    `model_catalog.enabled: false` (the curated model lists come from openrouter.ai and
    raw.githubusercontent.com, which the policy blocks)
  - `_config_version: 57` (v1.0.2's schema; existing sandboxes: `hermes config migrate`). Without it Hermes logs "config predates version 12"
    and skips migrations.
  - Hermes warns that `context_length` pins `qwen` at 65,536 while llama-server advertises 131,072.
    The pin is intended (64k per model in router mode).
- Self-update checks are off: there is no `.git` in `/opt/hermes`, and `/opt/hermes/install-stamp.json`
  (written by Hermes's `scripts/write_install_stamp.py`, `updateMechanism: external`) supplies the
  version. `hermes --version` prints `v1.0.2 … upstream 750c82d8`, `Install method: unknown`, and
  does not contact GitHub. Upgrade by bumping the image.
- `hermes chat` hands the turn to a background `hermes gateway run --idle-exit` process (exits
  after 600 s idle). It keeps the config it started with: after editing `config.yaml`, stop it
  (`pkill -f 'hermes_cli.main --profile default gateway'`) or wait for it to exit.
- Hermes's "owner-death supervisor" cannot run in OpenShell: `kill(-pgid, 0)` returns EPERM in the
  sandbox, so `process_supervisor.sh` exits 2 and Hermes logs `owner-death supervisor exited
  (status 2)`. Only Hermes's safety net for orphaned children after a crash is lost; tools work.
- `/etc/openshell/policy.yaml` = the pi policy plus `/opt` read-only, `/dev/pts` read-write (PTYs
  for the terminal tool and REPL, from NemoClaw's Hermes policy), GET-only PyPI, and GET-only
  `hermes-agent.nousresearch.com/docs/api/**` + `nousresearch.github.io` (plugin catalog refresh).
  It does not allow the model endpoint: the `studio` provider adds that. Gateway 0.1.7 rejects
  `tls: terminate` ("unknown tls value"), so unlike the pi policy it omits that field.

## Model access: the `studio` provider

The provider profile `studio-llama` (provider `studio`) holds the llama-server key. In the sandbox,
`OPENAI_API_KEY` is only a placeholder (`openshell:resolve:env:v1…`); the OpenShell proxy replaces
it with the real bearer token on requests to `172.16.10.56:8000`, and only for the binaries listed
in the profile. For Hermes these must include its interpreter, whose real path is under
`/opt/uv-python`:

```yaml
binaries:
  # ... existing entries (curl, /usr/bin/python3, /sandbox/.uv/python/**, /sandbox/.venv/**)
  - /opt/hermes/.venv/**
  - /opt/uv-python/**
```

## Run in OpenShell

```bash
openshell sandbox create --name hermes --from ghcr.io/stephenl03/hermes:1.0.2 \
  --provider studio --memory 4Gi --detach -- sleep infinity
openshell sandbox connect hermes            # then run: hermes
# one-shot, non-interactive:
openshell sandbox exec -n hermes -- hermes chat -Q --yolo -q "Create /sandbox/work/hello.py ..."
```

OpenShell replaces the image's CMD with its supervisor, so always pass the command after `--`.
`--yolo` skips Hermes's dangerous-command approval prompts, which a non-interactive run cannot
answer; OpenShell's policy still applies.

## Upgrading an existing sandbox (keep the `/sandbox` PVC)

OpenShell 0.1.10 cannot change a sandbox's image in place (`UpdateSandbox` image updates are off on
this gateway), so recreate the sandbox under the same name. The agent-sandbox controller adopts an
unowned PVC whose `agents.x-k8s.io/sandbox-name-hash` label matches the name, so orphan it first
(done for 0.23.5 -> 1.0.2 on 2026-12-11):

```bash
PV=$(kubectl -n openshell get pvc workspace-default--hermes -o jsonpath='{.spec.volumeName}')
kubectl patch pv "$PV" -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'   # safety net
openshell sandbox stop hermes
kubectl -n openshell patch pvc workspace-default--hermes --type=json \
  -p '[{"op":"remove","path":"/metadata/ownerReferences"}]'
openshell sandbox delete hermes            # PVC stays Bound
openshell sandbox create --name hermes --from ghcr.io/stephenl03/hermes:<new version> \
  --provider studio --provider telegram --provider github --memory 4Gi --detach --no-tty \
  --restart-policy always --env TELEGRAM_ALLOWED_USERS=<id> -- hermes gateway run --no-supervise
kubectl patch pv "$PV" -p '{"spec":{"persistentVolumeReclaimPolicy":"Delete"}}'
openshell sandbox exec -n hermes --no-tty -- hermes config migrate </dev/null   # gateway boot also migrates
```

The recreated sandbox re-adopts the existing PVC at its current size (64Gi since 2026-12-11), not
the 5Gi default; check with `df -h /sandbox` afterwards.

Use a tag the nodes have never pulled (pods use `IfNotPresent`). The policy CronJob re-applies the
GitOps policy within 5 minutes. Since v1.0, Hermes tries to install catalog "default plugins" at
boot; they fail here (the policy blocks python-build-standalone downloads) and are retried with
backoff, logged in `~/.hermes/logs/default-plugins.log`. Harmless.

## Telegram gateway (always-on)

`hermes gateway run` as the sandbox's main process, long-polling the Telegram Bot API (no webhook,
no inbound port; the API server on 8642 stays off).

- **Token:** provider `telegram` from the profile in `providers/telegram.yaml`. Inside the sandbox
  `TELEGRAM_BOT_TOKEN` is a placeholder; python-telegram-bot puts it in the URL path
  (`/bot<TOKEN>/getUpdates`) and the OpenShell proxy swaps in the real token only for
  `api.telegram.org:443` and only for `/opt/hermes/.venv/**` and `/opt/uv-python/**`. The
  profile's endpoint is composed into the effective policy, so the image policy does not list
  Telegram.
- **Two credentials, same token (OpenShell 0.1.8+):** a path credential is bound to one
  `path_template`, so `TELEGRAM_BOT_TOKEN` covers `/bot{credential}` (`path_subtree`) and
  `TELEGRAM_FILE_TOKEN` covers `/file/bot{credential}` (photo/file downloads).
  `patches/telegram_file_token.py` makes Hermes build file URLs from `TELEGRAM_FILE_TOKEN`.
  Without it, downloads fail with `credential_placement_mismatch` ("Couldn't download your
  photo (Forbidden)").
- **Who can talk to it:** `TELEGRAM_ALLOWED_USERS=<numeric user id>` (sandbox `--env`; not a
  secret). Everyone else is denied; `unauthorized_dm_behavior: ignore` in `config.yaml` means
  unknown senders get no reply at all (Hermes's default `pair` would send them a pairing code).
  Never set `GATEWAY_ALLOW_ALL_USERS` / `TELEGRAM_ALLOW_ALL_USERS`.
- `HERMES_TELEGRAM_DISABLE_FALLBACK_IPS=true` (image ENV) skips Hermes's DNS-over-HTTPS lookup of
  fallback IPs, which the policy would block; the proxy resolves `api.telegram.org`.
- `--restart-policy always`: when `hermes gateway run` exits (crash, kill), the OpenShell gateway
  replaces the runtime and runs the same command again (tested: kill -> `Restart count: 1`, new
  pod, Telegram reconnected, `/sandbox` kept). It does not cover a pod that dies underneath the
  supervisor: deleting the pod (and likely a node reboot) leaves the sandbox in `Error`
  (`PodFailed`, `SandboxSuspended`). Recover with
  `openshell sandbox stop hermes && openshell sandbox start hermes` (tested: same command,
  `/sandbox` PVC kept).

```bash
openshell profile import -f images/hermes/providers/telegram.yaml
TELEGRAM_BOT_TOKEN=... TELEGRAM_FILE_TOKEN=<same token> openshell provider create \
  --name telegram --type telegram \
  --credential TELEGRAM_BOT_TOKEN --credential TELEGRAM_FILE_TOKEN   # read from the env, not argv
openshell sandbox create --name hermes --from ghcr.io/stephenl03/hermes:sha-<commit> \
  --provider studio --provider telegram --memory 4Gi --detach --no-tty \
  --restart-policy always --env TELEGRAM_ALLOWED_USERS=<your telegram user id> \
  -- hermes gateway run --no-supervise
openshell logs hermes                       # "[telegram] Connected to Telegram (polling mode)"
```

Only one process may poll a bot token: do not call `getUpdates` for this bot anywhere else, and
do not start a second gateway inside the sandbox. If `~/.hermes/logs/gateway.log` shows
`Telegram polling conflict (n/5)` while the sandbox's own log (`openshell logs hermes`) shows no
second `getUpdates`, something outside the sandbox is polling the token. Hermes retries 5 times,
then reconnects 3 times (120 s apart), then parks Telegram as `token_in_use_elsewhere` until the
gateway restarts. Stop the other poller (or revoke the token in @BotFather and
`openshell provider update telegram --credential TELEGRAM_BOT_TOKEN`), then restart the sandbox.

## Coding agents: Claude Code and Codex (subscriptions)

The image ships `claude` (Claude Code native binary) and `codex` (Codex static binary). Hermes
drives them through its bundled `claude-code` and `codex` skills (terminal tool). Both use
subscriptions, and neither real credential is readable inside the sandbox.

- **Claude Code (Pro/Max):** `claude setup-token` on a trusted machine makes a long-lived
  (about 1 year) OAuth token. It is stored in provider `claude-sub` (profile
  `images/claude-code/providers/claude-code-oauth.yaml`, imported `--global`). Inside the sandbox
  `CLAUDE_CODE_OAUTH_TOKEN` is a placeholder; the proxy sends the real token as
  `Authorization: Bearer` to `api.anthropic.com` for `/usr/local/bin/claude` only. No refresh is
  needed, so the gateway's refresh worker is not used.
- **Codex (ChatGPT plan):** gateway-managed OAuth, from NVIDIA's `examples/codex-app-server`.
  The gateway keeps the refresh token and rotates the access token (`providers/codex.yaml`,
  `oauth2_refresh_token`). The sandbox gets placeholders in `CODEX_AUTH_ACCESS_TOKEN` and
  `CODEX_AUTH_ACCOUNT_ID`. `/usr/local/bin/codex` (`bin/codex`) writes `~/.codex/auth.json`
  with `auth_mode: chatgptAuthTokens` and an empty refresh token on every run, then execs
  `/opt/codex/bin/codex`, the only binary the profile allows to reach OpenAI.
- Use a **separate** Codex login for the gateway. OpenAI rotates refresh tokens, so sharing your
  desktop login would log one of them out.
- Usage counts against your Claude and ChatGPT plan limits.

```bash
# Claude: run in your own terminal, so the token is not echoed or logged.
claude setup-token                       # copy the sk-ant-oat01-... token it prints
openshell profile import -f images/claude-code/providers/claude-code-oauth.yaml --global
read -rs CLAUDE_CODE_OAUTH_TOKEN && export CLAUDE_CODE_OAUTH_TOKEN \
  && openshell provider create --name claude-sub --type claude-code-oauth \
       --credential CLAUDE_CODE_OAUTH_TOKEN; unset CLAUDE_CODE_OAUTH_TOKEN

# Codex: a separate login, used only to bootstrap the gateway.
export CODEX_BOOTSTRAP_HOME="$HOME/.config/openshell/codex-bootstrap"
mkdir -p "$CODEX_BOOTSTRAP_HOME" && chmod 700 "$CODEX_BOOTSTRAP_HOME"
CODEX_HOME="$CODEX_BOOTSTRAP_HOME" codex -c cli_auth_credentials_store=file login --device-auth
openshell profile import -f images/hermes/providers/codex.yaml
AUTH="$CODEX_BOOTSTRAP_HOME/auth.json"
openshell provider create --name codex --type codex \
  --credential "CODEX_AUTH_ACCESS_TOKEN=$(jq -er .tokens.access_token "$AUTH")" \
  --credential "CODEX_AUTH_ACCOUNT_ID=$(jq -er .tokens.account_id "$AUTH")"
env "CODEX_AUTH_REFRESH_TOKEN=$(jq -er .tokens.refresh_token "$AUTH")" \
  openshell provider refresh configure codex --credential-key CODEX_AUTH_ACCESS_TOKEN \
    --strategy oauth2-refresh-token --material client_id=app_EMoamEEZ73f0CkXaXp7hrann \
    --secret-material-env refresh_token=CODEX_AUTH_REFRESH_TOKEN
openshell provider refresh rotate codex --credential-key CODEX_AUTH_ACCESS_TOKEN
rm -f "$AUTH"                            # the gateway owns the session now; do not `codex logout`

# Attach both to the running sandbox.
openshell sandbox provider attach hermes claude-sub
openshell sandbox provider attach hermes codex
```

## Provenance

- Install approach adapted from NVIDIA/NemoClaw `agents/hermes/Dockerfile.base` (uv sync from the
  release lockfile, symlink into `/usr/local/bin`), without NemoClaw's patches, Node workspaces and
  messaging extras. Hermes (v0.23.5 through v1.0.2) needs Python 3.14 (every core dependency is marked
  `python_version >= '3.14'`), so the system Python is not used for Hermes.
- Upstream's own `Dockerfile` (Debian, s6-overlay, Chromium, Node TUI/web build) was not reused.

## Browser (remote Kasm Chrome) and GitHub PRs

- Browser: two Kasm Chrome pods on k3s (k3s-cluster `cluster/apps/default/hermes-browser`). Set
  `BROWSER_CDP_URL=http://10.43.200.11:9222` (disposable) in `/sandbox/.hermes/.env`; the persistent
  one is `/browser connect http://10.43.200.10:9222`. Policy rules `hermes_browser` and
  `hermes_browser_temp` in `config/policy.yaml`. Restart the gateway after config changes (settings
  are cached per process). Existing chat sessions keep their old tool list: send `/new`.
- GitHub: provider profile [`providers/github-pr.yaml`](providers/github-pr.yaml). Fine-grained PAT
  (only `k3s-cluster`, Contents + Pull requests read/write) in Bitwarden item `hermes github-pr token`
  (Home, Default collection):

  ```bash
  openshell profile import -f images/hermes/providers/github-pr.yaml
  read -rs GH_TOKEN && export GH_TOKEN && openshell provider create --name github --type github-pr --credential GH_TOKEN; unset GH_TOKEN
  openshell sandbox provider attach hermes github   # then sandbox stop/start
  ```

  Verified 2026-12-02: push and `gh pr create` work; `gh pr merge` (GraphQL) and
  `PUT /pulls/<n>/merge` return `policy_denied`.
- Live sandbox policy is GitOps-managed: k3s-cluster `cluster/apps/default/openshell/policies/hermes.yaml`,
  applied every 5 minutes by the `openshell-policy-sync` CronJob. Hermes requests access by PR to it.

## Copying files to TrueNAS (rsync over SSH)

Large files (models, datasets, downloads) are worked on in `/sandbox/work` (the `/sandbox` PVC is
64 GiB) and then moved to the TrueNAS box: user `hermes`, dataset `storage-x/hermes`, path
`/mnt/storage-x/hermes`.

- **Image:** `rsync` and `openssh-client` (since `1.0.2-1`).
- **Policy:** rule `truenas_rsync` allows `172.16.10.145:22` (`allowed_ips: 172.16.10.145/32`)
  for `/usr/bin/ssh` and `/usr/bin/rsync` only. The host is an IP because OpenShell DNS returns
  198.18.x.x for names. The live copy is the GitOps file in k3s-cluster
  (`cluster/apps/default/openshell/policies/hermes.yaml`); keep both in sync.
- **Key:** ed25519, comment `hermes@openshell`, in Bitwarden as "hermes truenas rsync ssh key"
  (Home org, Default collection). Installed in the sandbox at `/sandbox/.ssh/truenas_hermes`
  (600, owned by `sandbox`); the public key goes into the TrueNAS user's authorized keys.
- **SSH config** (`/sandbox/.ssh/config`, `HOME=/sandbox`), on the PVC so it survives image
  upgrades:

  ```
  Host truenas
    HostName 172.16.10.145
    User hermes
    IdentityFile /sandbox/.ssh/truenas_hermes
    IdentitiesOnly yes
    StrictHostKeyChecking accept-new
  ```

```bash
rsync -a --partial --progress /sandbox/work/<file-or-dir> truenas:/mnt/storage-x/hermes/<topic>/
ssh -o BatchMode=yes truenas true      # connectivity check
```

`SOUL.md` tells Hermes to do this and to delete the local copy only after a successful rsync.
To reinstall the key, pipe it from Bitwarden into
`openshell sandbox exec -n hermes --no-tty -- sh -c 'umask 077; cat > /sandbox/.ssh/truenas_hermes'`.
