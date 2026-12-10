#!/bin/zsh
# Points this clone's hooks at Scripts/hooks (the pre-push test run).
set -e
cd "$(git rev-parse --show-toplevel)"
git config core.hooksPath Scripts/hooks
echo "Hooks installed: core.hooksPath = Scripts/hooks"

# git opens the SSH connection before it runs the pre-push hook, and the tests
# take long enough for GitHub to drop an idle one: the push then fails after
# they pass. Keep-alives hold it open. A setting of your own is left alone.
keepalive="ssh -o ServerAliveInterval=30"
current=$(git config --get core.sshCommand || true)
if [[ -z "$current" ]]; then
  git config core.sshCommand "$keepalive"
  echo "Set core.sshCommand = $keepalive"
elif [[ "$current" != *ServerAliveInterval* ]]; then
  echo "core.sshCommand is already set to: $current"
  echo "Add -o ServerAliveInterval=30 to it, or a long test run can drop the push."
fi
