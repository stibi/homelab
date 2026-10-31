# The stack was created by hand at sign-up and is only read here: managing it
# would put deleting the whole stack one bad plan away.
data "grafana_cloud_stack" "this" {
  slug = var.stack_slug
}

# Write-only and confined to this one stack. A leaked token can push junk
# series, but cannot read any data back or touch anything else in the org.
resource "grafana_cloud_access_policy" "alloy" {
  region       = data.grafana_cloud_stack.this.region_slug
  name         = "alloy-metrics-write"
  display_name = "Alloy metrics write (homelab)"
  scopes       = ["metrics:write"]

  realm {
    type       = "stack"
    identifier = data.grafana_cloud_stack.this.id
  }
}

resource "grafana_cloud_access_policy_token" "alloy" {
  for_each = var.alloy_hosts

  region           = data.grafana_cloud_stack.this.region_slug
  access_policy_id = grafana_cloud_access_policy.alloy.policy_id
  name             = "alloy-${each.key}"
}
