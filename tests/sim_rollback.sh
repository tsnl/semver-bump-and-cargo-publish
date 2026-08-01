#!/usr/bin/env bash
# Run the real rollback step (extracted from action.yml) against a local bare
# origin, in both modes, under Actions' shell options.
#
#   force-push -> origin main back at the pre-bump commit, tag gone
#   revert     -> origin main gains a revert commit restoring pre-bump
#                 content, tag gone
# Both must exit 1: a rollback is still a failed release.
set -euo pipefail
cd "$(dirname "$0")/.."

root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT

make_repos() { # name -> prints clone path
    local bare="$root/$1-origin.git" clone="$root/$1-clone"
    git init -q --bare "$bare"
    git init -q "$clone"
    (
        cd "$clone"
        git config user.email test@example.com
        git config user.name test
        git remote add origin "$bare"
        git checkout -qB main
        echo base > f
        git add f && git commit -qm base
        git push -qu origin main
        echo bump > f
        git add f && git commit -qm "Bump version to v9.9.9"
        git tag v9.9.9
        git push -q origin main v9.9.9
    )
    echo "$clone"
}

run_mode() { # mode
    local mode=$1 clone
    clone=$(make_repos "$mode")
    python3 tests/extract_step.py action.yml "Rollback if publish failed" "{
        \"steps.bump_version.outputs.tag_name\": \"v9.9.9\",
        \"inputs.rollback_mode\": \"$mode\",
        \"inputs.branch\": \"main\"
    }" > "$root/rollback-$mode.sh"

    local code=0
    (cd "$clone" && bash -e -o pipefail "$root/rollback-$mode.sh" >/dev/null 2>&1) || code=$?
    [ "$code" = 1 ] || { echo "FAIL $mode: rollback must exit 1 (failed release), got $code"; exit 1; }

    local origin="$root/$mode-origin.git"
    if git -C "$origin" rev-parse -q --verify refs/tags/v9.9.9 >/dev/null; then
        echo "FAIL $mode: tag still on origin"
        exit 1
    fi
    local subject content
    subject=$(git -C "$origin" log -1 --format=%s main)
    content=$(git -C "$origin" show main:f)
    case $mode in
        force-push)
            [ "$subject" = base ] || { echo "FAIL force-push: origin main at '$subject', wanted 'base'"; exit 1; }
            ;;
        revert)
            case $subject in Revert*) ;; *) echo "FAIL revert: origin main at '$subject', wanted a revert commit"; exit 1 ;; esac
            [ "$content" = base ] || { echo "FAIL revert: content is '$content', wanted 'base'"; exit 1; }
            ;;
    esac
    echo "ok  $mode: tag deleted, origin main correct ('$subject')"
}

run_mode force-push
run_mode revert
echo "sim_rollback: both modes behave"
