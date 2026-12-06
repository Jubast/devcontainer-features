#!/bin/bash
set -e

source dev-container-features-test-lib

check "codex pinned to 0.166.0" bash -c "codex --version 2>&1 | grep -F '0.166.0'"

check "code mode host is executable" test -x /usr/local/bin/codex-code-mode-host
check "code mode host runs" codex-code-mode-host --help

reportResults
