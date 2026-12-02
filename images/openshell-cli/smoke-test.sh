# Standalone checks (SMOKE_STANDALONE: not a sandbox image, so
# only the fail/check_version helpers from scripts/smoke-common.sh are used).
[ "$(id -u):$(id -g)" = "10001:10001" ] || fail "running as $(id -u):$(id -g), want 10001:10001"
[ "$(command -v openshell)" = /usr/local/bin/openshell ] || fail "openshell not at /usr/local/bin/openshell"
check_version "openshell --version" "$(openshell --version 2>&1)"
openshell policy set --help >/dev/null || fail "openshell policy set --help failed"
echo "SMOKE TEST PASSED"
