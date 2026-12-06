#!/bin/bash
set -e

source dev-container-features-test-lib

check "runs on debian" grep -q "^ID=debian" /etc/os-release
check "herdr on PATH" command -v herdr
check "hc on PATH" command -v hc
check "orca-ide on PATH" command -v orca-ide
check "git-credential-manager on PATH" command -v git-credential-manager
check "glab on PATH" command -v glab
for tool in kubectl helm kustomize oc kubeconform pluto conftest; do
    check "$tool on PATH" command -v "$tool"
done
check "yq on PATH" command -v yq
check "claude on PATH" command -v claude
check "codex on PATH" command -v codex
check "codex-code-mode-host on PATH" command -v codex-code-mode-host
check "copilot on PATH" command -v copilot
check "shellcheck on PATH" command -v shellcheck
check "yamllint on PATH" command -v yamllint
check "git-credential-manager runs (needs git and ICU)" git-credential-manager --version

reportResults
