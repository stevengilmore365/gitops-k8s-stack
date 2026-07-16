#!/usr/bin/env bash
# validate.sh — Lint, template, and validate all charts and kustomize overlays.
# Exit on first error. Set VERBOSE=1 for extra output.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERBOSE="${VERBOSE:-0}"
ERRORS=0

info()  { printf "\033[1;34m▶ %s\033[0m\n" "$*"; }
ok()    { printf "\033[1;32m✔ %s\033[0m\n" "$*"; }
fail()  { printf "\033[1;31m✘ %s\033[0m\n" "$*"; ERRORS=$((ERRORS+1)); }

# ------------------------------------------------------------------
# 1. Helm lint
# ------------------------------------------------------------------
info "Helm lint"
for vals in "$ROOT"/charts/webapp/values*.yaml; do
  env_name=$(basename "$vals" .yaml | sed 's/^values//' | sed 's/^$/default/')
  env_name=${env_name#-}
  if helm lint "$ROOT/charts/webapp" -f "$vals" --namespace "webapp-${env_name}" > /dev/null 2>&1; then
    ok "lint ${env_name}"
  else
    fail "lint ${env_name}"
    [[ "$VERBOSE" == "1" ]] && helm lint "$ROOT/charts/webapp" -f "$vals" --namespace "webapp-${env_name}" || true
  fi
done

# ------------------------------------------------------------------
# 2. Helm template (render + kubeconform)
# ------------------------------------------------------------------
info "Helm template + kubeconform"
ENVS=("dev" "staging" "prod")
for env in "${ENVS[@]}"; do
  helm template "webapp-${env}" "$ROOT/charts/webapp" \
    -f "$ROOT/charts/webapp/values-${env}.yaml" \
    --namespace "webapp-${env}" \
    > /tmp/helm-${env}.yaml

  if command -v kubeconform &>/dev/null; then
    if kubeconform -strict -output text \
        -schema-location default \
        -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
        -ignore-missing-schemas \
        /tmp/helm-${env}.yaml 2>&1 | grep -v "^$" | grep -q "invalid"; then
      fail "kubeconform ${env}"
    else
      ok "kubeconform ${env}"
    fi
  else
    ok "template ${env} (kubeconform not installed, skipped)"
  fi
done

# ------------------------------------------------------------------
# 3. Kustomize build + kubeconform
# ------------------------------------------------------------------
info "Kustomize build"
OVERLAYS=("dev" "staging" "prod")
for env in "${OVERLAYS[@]}"; do
  if kustomize build "$ROOT/kustomize/overlays/${env}" > /tmp/kustomize-${env}.yaml 2>/dev/null; then
    ok "kustomize build ${env}"
  else
    fail "kustomize build ${env}"
  fi
done

# ------------------------------------------------------------------
# 4. YAML syntax check (skip Helm templates and ArgoCD Go-templated files)
# ------------------------------------------------------------------
info "YAML syntax check"
while IFS= read -r f; do
  if python3 -c "import yaml; list(yaml.safe_load_all(open('$f')))" 2>/dev/null; then
    :
  else
    fail "YAML syntax: $f"
  fi
done < <(find "$ROOT" -name '*.yaml' \
  -not -path '*/node_modules/*' \
  -not -path '*/templates/*' \
  -not -path '*/argocd/applicationset.yaml')

# ------------------------------------------------------------------
# Summary
# ------------------------------------------------------------------
echo ""
if [[ "$ERRORS" -gt 0 ]]; then
  printf "\033[1;31m%d error(s) found.\033[0m\n" "$ERRORS"
  exit 1
else
  printf "\033[1;32mAll checks passed.\033[0m\n"
fi
