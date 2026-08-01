#!/usr/bin/env bash
# Run the real registry-confirmation step (extracted from action.yml) through
# every decision path, under the same shell options GitHub Actions uses for
# `shell: bash` (-e -o pipefail).
#
# The step exists because `cargo publish` can fail after the upload landed;
# these paths pin the resulting contract:
#   live         -> keep commit+tag, report published=true, exit 0
#   missing      -> confirmed_unpublished=true (rollback may proceed), exit 0
#   unreachable  -> keep commit+tag, NO rollback flag, exit 1
#   flaky        -> one unreachable probe must not mask a later confirmed 404
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"

python3 tests/extract_step.py action.yml verify_publish '{
  "steps.package_info.outputs.name": "demo-crate",
  "steps.bump_version.outputs.new_version": "1.2.3",
  "steps.bump_version.outputs.tag_name": "v1.2.3"
}' > "$work/verify.sh"

printf '#!/bin/bash\nexit 0\n' > "$work/bin/sleep"
chmod +x "$work/bin/sleep"

run_case() { # mode expected_exit expected_outputs
    local mode=$1 want_exit=$2 want_out=$3
    cat > "$work/bin/curl" <<EOF
#!/bin/bash
case "$mode" in
  live)        printf 200 ;;
  missing)     printf 404 ;;
  unreachable) printf 000; exit 7 ;;
  flaky)       if [ -f "$work/flaky-once" ]; then printf 404
               else touch "$work/flaky-once"; printf 000; exit 7; fi ;;
esac
EOF
    chmod +x "$work/bin/curl"
    rm -f "$work/flaky-once" "$work/out"
    : > "$work/out"
    local code=0
    PATH="$work/bin:$PATH" GITHUB_OUTPUT="$work/out" \
        bash -e -o pipefail "$work/verify.sh" >/dev/null 2>&1 || code=$?
    local out
    out=$(tr -d '\n' < "$work/out")
    [ "$code" = "$want_exit" ] || { echo "FAIL $mode: exit $code, wanted $want_exit"; exit 1; }
    [ "$out" = "$want_out" ] || { echo "FAIL $mode: outputs [$out], wanted [$want_out]"; exit 1; }
    echo "ok  $mode: exit=$code outputs=[$out]"
}

run_case live        0 "published=true"
run_case missing     0 "confirmed_unpublished=true"
run_case unreachable 1 ""
run_case flaky       0 "confirmed_unpublished=true"
echo "sim_verify_publish: all paths behave"
