#!/bin/zsh
# Points this clone's hooks at Scripts/hooks (the pre-push test run).
set -e
cd "$(git rev-parse --show-toplevel)"
git config core.hooksPath Scripts/hooks
echo "Hooks installed: core.hooksPath = Scripts/hooks"
// t
