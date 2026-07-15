.PHONY: lint validate build diff clean help

CHART    := charts/webapp
ENVS     := dev staging prod
KUSTDIR  := kustomize

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-18s\033[0m %s\n", $$1, $$2}'

lint: ## Lint all Helm charts per environment
	@for env in $(ENVS); do \
		echo "▶ Linting $${env}..."; \
		helm lint $(CHART) -f $(CHART)/values-$${env}.yaml -n webapp-$${env} || exit 1; \
	done
	@echo "✔ All charts lint clean"

validate: ## Run full validation suite (lint + template + kubeconform + kustomize)
	bash scripts/validate.sh

build: ## Render all Helm charts to /tmp/
	@for env in $(ENVS); do \
		helm template webapp-$${env} $(CHART) -f $(CHART)/values-$${env}.yaml -n webapp-$${env} > /tmp/helm-$${env}.yaml; \
		echo "✔ /tmp/helm-$${env}.yaml"; \
	done
	@for env in $(ENVS); do \
		kustomize build $(KUSTDIR)/overlays/$${env} > /tmp/kustomize-$${env}.yaml; \
		echo "✔ /tmp/kustomize-$${env}.yaml"; \
	done

diff: ## Diff current rendered output vs previous build
	@for env in $(ENVS); do \
		helm template webapp-$${env} $(CHART) -f $(CHART)/values-$${env}.yaml -n webapp-$${env} > /tmp/helm-$${env}.new.yaml; \
		if [ -f /tmp/helm-$${env}.yaml ]; then \
			echo "▶ Diff $${env}:"; \
			diff -u /tmp/helm-$${env}.yaml /tmp/helm-$${env}.new.yaml || true; \
		fi; \
		mv /tmp/helm-$${env}.new.yaml /tmp/helm-$${env}.yaml; \
	done

template: ## Render a single environment (e.g., make template ENV=dev)
	@test -n "$(ENV)" || (echo "Usage: make template ENV=dev" && exit 1)
	helm template webapp-$(ENV) $(CHART) -f $(CHART)/values-$(ENV).yaml -n webapp-$(ENV)

clean: ## Remove rendered files
	rm -f /tmp/helm-*.yaml /tmp/kustomize-*.yaml
	@echo "✔ Cleaned /tmp/"
