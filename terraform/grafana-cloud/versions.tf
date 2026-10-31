terraform {
  # asdf pins 1.16.5 globally (inventory/group_vars/workstations.yml).
  required_version = "~> 1.16"

  required_providers {
    grafana = {
      source  = "grafana/grafana"
      version = "~> 4.50"
    }
  }
}

# Authenticates with a Cloud access policy token created by hand in the Grafana
# Cloud portal, read from GRAFANA_CLOUD_ACCESS_POLICY_TOKEN. Scopes it needs:
# stacks:read, accesspolicies:read, accesspolicies:write, accesspolicies:delete.
provider "grafana" {}
