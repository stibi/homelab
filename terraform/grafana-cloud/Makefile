TF_CMD := terraform

# Space-separated resource addresses, e.g. make target-plan TARGET='grafana_cloud_access_policy_token.alloy["zase-prace"]'
TARGET ?=
TARGET_ARGS := $(foreach t,$(TARGET),-target='$(t)')

.PHONY: init plan plan-file apply target-plan target-apply check-target check-env

init:
	@echo "Running init with $(TF_CMD)..."
	$(TF_CMD) init

plan: check-env
	@echo "Running plan with $(TF_CMD)..."
	$(TF_CMD) plan

# Uncoloured plan in a new /tmp file; honours TARGET when set.
plan-file: check-env
	@f=$$(mktemp /tmp/tf-plan.XXXXXX) && echo "Writing plan to $$f..." && \
	$(TF_CMD) plan -no-color $(TARGET_ARGS) >"$$f" 2>&1; rc=$$?; \
	grep -E '^(Plan:|No changes|Error:)' "$$f"; echo "Plan saved to $$f"; exit $$rc

apply: check-env
	@echo "Running apply with $(TF_CMD)..."
	$(TF_CMD) apply

target-plan: check-env check-target
	@echo "Running targeted plan with $(TF_CMD)..."
	$(TF_CMD) plan $(TARGET_ARGS)

target-apply: check-env check-target
	@echo "Running targeted apply with $(TF_CMD)..."
	$(TF_CMD) apply $(TARGET_ARGS)

check-target:
	@test -n "$(strip $(TARGET))" || { echo "TARGET is required, e.g. make $(MAKECMDGOALS) TARGET='grafana_cloud_access_policy_token.alloy[\"zase-prace\"]'" >&2; exit 1; }

# Without these, the provider fails auth and terraform prompts for stack_slug.
check-env:
	@test -n "$$GRAFANA_CLOUD_ACCESS_POLICY_TOKEN" || { echo "GRAFANA_CLOUD_ACCESS_POLICY_TOKEN is not set (see README, Grafana Cloud one-off setup)" >&2; exit 1; }
	@test -n "$$TF_VAR_stack_slug" || { echo "TF_VAR_stack_slug is not set (the <slug> in <slug>.grafana.net)" >&2; exit 1; }
