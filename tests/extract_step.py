#!/usr/bin/env python3
"""Extract one step's `run` body from action.yml, with `${{ }}` expressions
substituted from a JSON mapping (anything unmapped becomes the literal EXPR).

Usage: extract_step.py <action.yml> <step id or name> ['{"expr": "value", ...}']

This is what lets the simulations execute the *real* step scripts instead of
copies that drift.
"""

import json
import re
import sys

import yaml


def main() -> None:
    action_path, step_key = sys.argv[1], sys.argv[2]
    subs = json.loads(sys.argv[3]) if len(sys.argv) > 3 else {}
    steps = yaml.safe_load(open(action_path))["runs"]["steps"]
    step = next(
        s for s in steps if step_key in (s.get("id"), s.get("name"))
    )

    def sub(match: re.Match) -> str:
        return subs.get(match.group(1).strip(), "EXPR")

    sys.stdout.write(re.sub(r"\$\{\{(.*?)\}\}", sub, step["run"]))


if __name__ == "__main__":
    main()
