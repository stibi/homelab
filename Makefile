PLAYBOOK ?= playbooks/workstation.yml
LIMIT    ?= all
TAGS     ?=

ANSIBLE_ARGS := --limit $(LIMIT)
ifneq ($(TAGS),)
ANSIBLE_ARGS += --tags $(TAGS)
endif

# Ansible Vault password, for the host_vars/*/vault.yml files (gitignored, like
# this file). Only passed when present, so plays that need no secrets still
# run on a checkout without it.
ifneq ($(wildcard .vault_pass),)
ANSIBLE_ARGS += --vault-password-file .vault_pass
endif

.DEFAULT_GOAL := help

.PHONY: help deps lint check apply shell krew-latest agent-browser-latest

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-8s\033[0m %s\n", $$1, $$2}'

deps: ## Install ansible-core from apt
	sudo apt update && sudo apt install -y ansible-core

lint: ## Syntax-check the playbook
	ansible-playbook $(PLAYBOOK) --syntax-check

check: ## Dry run, showing what would change
	ansible-playbook $(PLAYBOOK) $(ANSIBLE_ARGS) --check --diff

apply: ## Apply the playbook
	ansible-playbook $(PLAYBOOK) $(ANSIBLE_ARGS) --diff

shell: ## Apply only the shell role
	$(MAKE) apply TAGS=shell

agent-browser-latest: ## Print current Agent Browser and Chrome pins
	@V=$$(curl -sL https://api.github.com/repos/vercel-labs/agent-browser/releases/latest \
	     | sed -n 's/.*"tag_name": "v\{0,1\}\([^"]*\)".*/\1/p'); \
	echo "agent_browser_version: $$V"; \
	printf "agent_browser_package_sha512: "; \
	curl -sL "https://registry.npmjs.org/agent-browser/-/agent-browser-$$V.tgz" \
	  | sha512sum | cut -d' ' -f1; \
	META=$$(curl -sL https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json); \
	CV=$$(printf '%s' "$$META" | jq -r '.channels.Stable.version'); \
	URL=$$(printf '%s' "$$META" | jq -r '.channels.Stable.downloads.chrome[] | select(.platform == "linux64") | .url'); \
	echo "agent_browser_chrome_version: $$CV"; \
	echo "Chrome URL: $$URL"; \
	printf "agent_browser_chrome_sha256: "; \
	curl -sL "$$URL" | sha256sum | cut -d' ' -f1

kubectl-latest: ## Print the current kubectl version and checksum, for pinning
	@V=$$(curl -sL https://dl.k8s.io/release/stable.txt); \
	echo "kubectl_version: $$V"; \
	echo "kubectl_sha256: $$(curl -sL https://dl.k8s.io/release/$$V/bin/linux/amd64/kubectl.sha256)"

krew-latest: ## Print current Krew/CNPG versions and checksums, for pinning
	@V=$$(curl -sL https://api.github.com/repos/kubernetes-sigs/krew/releases/latest \
	     | sed -n 's/.*"tag_name": "\([^"]*\)".*/\1/p'); \
	echo "krew_version: $$V"; \
	for arch in amd64 arm64; do \
	  printf "  %s: " $$arch; \
	  curl -sL https://github.com/kubernetes-sigs/krew/releases/download/$$V/krew-linux_$$arch.tar.gz.sha256; \
	done; \
	V=$$(curl -sL https://api.github.com/repos/cloudnative-pg/cloudnative-pg/releases/latest \
	     | sed -n 's/.*"tag_name": "v\{0,1\}\([^"]*\)".*/\1/p'); \
	echo "cnpg_plugin_version: $$V"; \
	curl -sL https://github.com/cloudnative-pg/cloudnative-pg/releases/download/v$$V/cnpg-$$V-checksums.txt \
	  | grep -E "kubectl-cnpg_$${V}_linux_(x86_64|arm64)\.tar\.gz$$" | sed 's/^/  /'

cli-latest: ## Print current CLI-tool versions and checksums, for pinning
	@for r in cli/cli:gh fluxcd/flux2:flux; do \
	  repo=$${r%%:*}; bin=$${r##*:}; \
	  V=$$(curl -sL https://api.github.com/repos/$$repo/releases/latest \
	       | sed -n 's/.*"tag_name": "v\{0,1\}\([^"]*\)".*/\1/p'); \
	  echo "$$bin $$V"; \
	  curl -sL https://github.com/$$repo/releases/download/v$$V/$${bin}_$${V}_checksums.txt \
	    | grep -E "linux_(amd64|arm64)\.tar\.gz$$" | sed 's/^/  /'; \
	done; \
	V=$$(curl -sL "https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/releases?per_page=1" \
	     | sed -n 's/.*"tag_name":"v\{0,1\}\([^"]*\)".*/\1/p' | head -1); \
	echo "glab $$V"; \
	curl -sL "https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/packages/generic/glab/$$V/checksums.txt" \
	  | grep -E "linux_(amd64|arm64)\.tar\.gz$$" | sed 's/^/  /'; \
	V=$$(curl -sL https://api.github.com/repos/cue-lang/cue/releases/latest \
	     | sed -n 's/.*"tag_name": "v\{0,1\}\([^"]*\)".*/\1/p'); \
	echo "cue $$V"; \
	echo "  cue publishes no checksums file - compute it:"; \
	echo "  curl -sL https://github.com/cue-lang/cue/releases/download/v$$V/cue_v$${V}_linux_amd64.tar.gz | sha256sum"; \
	V=$$(curl -sL https://api.github.com/repos/FiloSottile/age/releases/latest \
	     | sed -n 's/.*"tag_name": "v\{0,1\}\([^"]*\)".*/\1/p'); \
	echo "age $$V (Sigsum proofs, no conventional checksum manifest):"; \
	for arch in amd64 arm64; do \
	  echo "  $$arch: $$(curl -sL https://github.com/FiloSottile/age/releases/download/v$$V/age-v$${V}-linux-$$arch.tar.gz | sha256sum | cut -d' ' -f1)"; \
	done; \
	V=$$(curl -sL https://api.github.com/repos/helm/helm/releases/latest \
	     | sed -n 's/.*"tag_name": "v\{0,1\}\([^"]*\)".*/\1/p'); \
	echo "helm $$V"; \
	for arch in amd64 arm64; do \
	  curl -sL https://get.helm.sh/helm-v$${V}-linux-$$arch.tar.gz.sha256sum \
	    | sed 's/^/  /'; \
	done; \
	V=$$(curl -sL https://api.github.com/repos/kubernetes-sigs/kustomize/releases \
	     | sed -n 's/.*"tag_name": "kustomize\/v\([^"]*\)".*/\1/p' | head -1); \
	echo "kustomize $$V"; \
	curl -sL https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize/v$$V/checksums.txt \
	  | grep -E "kustomize_v$${V}_linux_(amd64|arm64)\.tar\.gz$$" | sed 's/^/  /'; \
	V=$$(curl -sL https://api.github.com/repos/kubecolor/kubecolor/releases/latest \
	     | sed -n 's/.*"tag_name": "v\{0,1\}\([^"]*\)".*/\1/p'); \
	echo "kubecolor $$V"; \
	curl -sL https://github.com/kubecolor/kubecolor/releases/download/v$$V/checksums.txt \
	  | grep -E "linux_(amd64|arm64)\.tar\.gz$$" | sed 's/^/  /'; \
	V=$$(curl -sL https://api.github.com/repos/nklmilojevic/sofka/releases/latest \
	     | sed -n 's/.*"tag_name": "v\{0,1\}\([^"]*\)".*/\1/p'); \
	echo "sofka $$V (GitHub release-asset digests):"; \
	curl -sL https://api.github.com/repos/nklmilojevic/sofka/releases/tags/v$$V \
	  | jq -r '.assets[] | select(.name | test("(aarch64|x86_64)-unknown-linux-gnu\\.tar\\.gz$$")) | "  \(.name) \(.digest)"'; \
	V=$$(curl -sL https://api.github.com/repos/astral-sh/uv/releases/latest \
	     | sed -n 's/.*"tag_name": "v\{0,1\}\([^"]*\)".*/\1/p'); \
	echo "uv $$V"; \
	for t in x86_64 aarch64; do \
	  curl -sL https://github.com/astral-sh/uv/releases/download/$$V/uv-$$t-unknown-linux-gnu.tar.gz.sha256 \
	    | sed 's/^/  /'; \
	done; \
	V=$$(curl -sL https://api.github.com/repos/dandavison/delta/releases/latest \
	     | sed -n 's/.*"tag_name": "\([^"]*\)".*/\1/p'); \
	echo "delta $$V (GitHub release-asset digests):"; \
	curl -sL https://api.github.com/repos/dandavison/delta/releases/tags/$$V \
	  | jq -r '.assets[] | select(.name | test("(aarch64|x86_64)-unknown-linux-gnu\\.tar\\.gz$$")) | "  \(.name) \(.digest)"'; \
	V=$$(curl -sL https://api.github.com/repos/starship/starship/releases/latest \
	     | sed -n 's/.*"tag_name": "v\{0,1\}\([^"]*\)".*/\1/p'); \
	echo "starship $$V"; \
	for t in x86_64 aarch64; do \
	  echo "  $$t: $$(curl -sL https://github.com/starship/starship/releases/download/v$$V/starship-$$t-unknown-linux-musl.tar.gz.sha256)"; \
	done

neolink-build: ## Build patched neolink in Docker into builds/neolink/out
	docker build --target out --output type=local,dest=builds/neolink/out builds/neolink
	@cd builds/neolink/out && find . -name 'neolink-*' ! -name '*.buildinfo' -printf '%f\n' | xargs sha256sum

talos-latest: ## Print current talosctl/omnictl versions and checksums, for pinning
	@for r in siderolabs/talos:talosctl siderolabs/omni:omnictl; do \
	  repo=$${r%%:*}; bin=$${r##*:}; \
	  V=$$(curl -sL https://api.github.com/repos/$$repo/releases/latest | sed -n 's/.*"tag_name": "\([^"]*\)".*/\1/p'); \
	  echo "$$bin $$V"; \
	  curl -sL https://github.com/$$repo/releases/download/$$V/sha256sum.txt \
	    | grep -E "$$bin-linux-(amd64|arm64)$$" | sed 's/^/  /'; \
	done
