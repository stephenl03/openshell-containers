# Image-specific checks (appended to scripts/smoke-common.sh).
[ "$(command -v hermes)" = /usr/local/bin/hermes ] || fail "hermes not at /usr/local/bin/hermes"
# VERSION may carry an image revision suffix (1.0.2-1); hermes reports the upstream version.
expected_version=${expected_version%%-*}
check_version "hermes --version" "$(hermes --version 2>&1)"
py=$(/opt/hermes/.venv/bin/python -c 'import sys; print("%d.%d" % sys.version_info[:2])')
[ "$py" = 3.14 ] || fail "venv python is $py, want 3.14"
case "$(readlink -f /opt/hermes/.venv/bin/python)" in /opt/uv-python/*) ;; *) fail "venv python not under /opt/uv-python";; esac
[ "$HERMES_HOME" = /sandbox/.hermes ] || fail "HERMES_HOME=$HERMES_HOME, want /sandbox/.hermes"
grep -q '^  base_url: http://172.16.10.56:8000/v1' "$HERMES_HOME/config.yaml" || fail "config.yaml missing studio base_url"
grep -qF '  api_key: ${OPENAI_API_KEY}' "$HERMES_HOME/config.yaml" || fail "config.yaml api_key is not the env reference"
[ ! -e "$HERMES_HOME/.env" ] && [ ! -e "$HERMES_HOME/auth.json" ] || fail "credentials in HERMES_HOME"
[ -z "${OPENAI_API_KEY:-}${ANTHROPIC_API_KEY:-}${OPENROUTER_API_KEY:-}" ] || fail "auth env baked into image"
for t in python3 tmux uv rsync ssh; do command -v "$t" >/dev/null || fail "missing $t"; done
rv=$(rsync --version) || fail "rsync --version failed"
echo "${rv%%$'\n'*}"
echo "ok: python $py at $(readlink -f /opt/hermes/.venv/bin/python), HERMES_HOME config present, no auth env"
echo "SMOKE TEST PASSED"
