# These two go into inventory/group_vars/workstations.yml.
output "alloy_remote_write_url" {
  value = data.grafana_cloud_stack.this.prometheus_remote_write_endpoint
}

output "alloy_remote_write_username" {
  value = data.grafana_cloud_stack.this.prometheus_user_id
}

# Read one with: terraform output -json alloy_tokens | jq -r '.["zase-prace"]'
output "alloy_tokens" {
  value     = { for h, t in grafana_cloud_access_policy_token.alloy : h => t.token }
  sensitive = true
}
