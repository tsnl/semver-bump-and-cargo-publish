#!/usr/bin/env bash
# Static checks over action.yml: it parses, step ids are unique, every
# `steps.<id>` reference resolves, and every run block passes `bash -n`
# (plus shellcheck at error severity, where installed).
set -euo pipefail
cd "$(dirname "$0")/.."

python3 - <<'PY'
import re
import yaml

d = yaml.safe_load(open("action.yml"))
steps = d["runs"]["steps"]
print(f"action.yml parses: {len(steps)} steps")

ids = [s["id"] for s in steps if "id" in s]
assert len(ids) == len(set(ids)), f"duplicate step ids: {ids}"

referenced = set(re.findall(r"steps\.([A-Za-z_][A-Za-z0-9_-]*)\.", open("action.yml").read()))
missing = referenced - set(ids)
assert not missing, f"expressions reference undefined step ids: {sorted(missing)}"
print(f"step-id references all resolve: {sorted(referenced)}")

known_inputs = set(d["inputs"])
used_inputs = set(re.findall(r"inputs\.([A-Za-z_][A-Za-z0-9_-]*)", open("action.yml").read()))
undefined = used_inputs - known_inputs
assert not undefined, f"expressions reference undefined inputs: {sorted(undefined)}"
print(f"input references all resolve ({len(used_inputs)} used)")
PY

scripts_dir=$(mktemp -d)
trap 'rm -rf "$scripts_dir"' EXIT
python3 - "$scripts_dir" <<'PY'
import re
import sys
import yaml

out = sys.argv[1]
d = yaml.safe_load(open("action.yml"))
for i, s in enumerate(d["runs"]["steps"]):
    if "run" not in s:
        continue
    # Substitute expressions with a parameter expansion, not a literal:
    # `${{ inputs.x }}` is a runtime-varying value, and a literal placeholder
    # turns real code like `[ -z "${{ inputs.token }}" ]` into a constant
    # expression shellcheck rightly rejects (SC2157).
    body = re.sub(r"\$\{\{.*?\}\}", "${EXPR:-}", s["run"])
    open(f"{out}/step-{i:02}.sh", "w").write(body)
PY

for f in "$scripts_dir"/*.sh; do
    bash -n "$f"
done
echo "bash -n: all run blocks parse"

if command -v shellcheck >/dev/null; then
    shellcheck -S error -s bash "$scripts_dir"/*.sh
    echo "shellcheck -S error: clean"
else
    echo "shellcheck not installed here; CI runs it"
fi
