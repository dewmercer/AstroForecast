#!/usr/bin/env bash
# scripts/install-git-hooks.sh
#
# Purpose:
#   Turns on the repository's git hooks (scripts/githooks: pre-commit and pre-push) for this clone by pointing
#   core.hooksPath at them. Run it once per clone; git config --unset core.hooksPath turns them off again.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
chmod +x scripts/githooks/*
git config core.hooksPath scripts/githooks
echo "Git hooks on: $(git config core.hooksPath) (pre-commit, pre-push)"
