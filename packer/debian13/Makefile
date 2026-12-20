VAR_FILE := debian13.pkrvars.hcl
NODE     ?= sklepjet
VM_ID    ?= 9001

# The packer@pve user and its Packer role already exist on the node; see
# "Packer" in the top-level README. Only the token secret has to come from
# the environment.
export PROXMOX_URL      ?= https://192.168.1.111:8006/api2/json
export PROXMOX_USERNAME ?= packer@pve!packer

.PHONY: build set-dhcp init validate check-env

# Builds the template on the node. -force is deliberately absent: with it,
# packer deletes any existing VM with the same vm_id first.
build: init check-env
	packer build -var-file=$(VAR_FILE) -var node=$(NODE) -var vm_id=$(VM_ID) .
	$(MAKE) set-dhcp

# Clones need ipconfig0. The template leaves networking to cloud-init, and
# with ipconfig0 unset Proxmox gives cloud-init a network config with no
# interfaces, so a clone boots with no address. proxmox-iso cannot set it, so
# it is set on the finished template; a clone can still override it.
set-dhcp: check-env
	curl -fsSk -X PUT \
	  -H "Authorization: PVEAPIToken=$(PROXMOX_USERNAME)=$$PROXMOX_TOKEN" \
	  --data-urlencode ipconfig0=ip=dhcp \
	  "$(PROXMOX_URL)/nodes/$(NODE)/qemu/$(VM_ID)/config"
	@echo

init:
	packer init .

# validate never contacts the API, but the plugin refuses to run without
# credentials, hence the placeholder when no real token is set.
validate: init
	PROXMOX_TOKEN="$${PROXMOX_TOKEN:-placeholder}" packer validate -var-file=$(VAR_FILE) .

check-env:
	@test -n "$$PROXMOX_TOKEN" || { echo "PROXMOX_TOKEN is not set: the secret of $(PROXMOX_USERNAME) (see README, Packer)" >&2; exit 1; }
