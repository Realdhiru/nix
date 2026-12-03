#!/usr/bin/env bash
# Pre-commit secret scanner for ~/nix.
# Rejects staged keys, EIKs, tokens, or credentials in public NixOS repo.
set -euo pipefail

fail=0

while IFS= read -r path; do
    [ -n "$path" ] || continue
    case "$path" in
        *.key|*.pem|*secrets/*|*eik*|*account.json|*relay.env|device.id)
            if [ "$path" != "dotfiles/secrets/.gitkeep" ]; then
                echo "ERROR: Secret/key filename staged for commit: $path" >&2
                fail=1
            fi
            ;;
    esac
done < <(git diff --cached --name-only --diff-filter=ACMR)

if git diff --cached -U0 --diff-filter=ACMR | grep -E '^\+' | grep -vE '^\+\+\+' \
    | grep -qE 'BEGIN [A-Z ]*PRIVATE KEY|AIza[0-9A-Za-z_-]{35}|ghp_[0-9A-Za-z]{36}|ya29\.[0-9A-Za-z_-]{20,}|Authorization: Bearer [A-Za-z0-9._-]{16,}'; then
    echo "ERROR: Potential secret or credential literal detected in staged diff." >&2
    fail=1
fi

exit "$fail"
