variable "stack_slug" {
  description = "Grafana Cloud stack slug, the <slug> in <slug>.grafana.net."
  type        = string
}

variable "alloy_hosts" {
  description = "Hosts running Alloy. Each gets its own token, so one can be revoked without touching the others."
  type        = set(string)
  default     = ["zase-prace"]

  validation {
    # Token names are restricted to lowercase letters, digits and hyphens.
    condition     = alltrue([for h in var.alloy_hosts : can(regex("^[a-z0-9-]+$", h))])
    error_message = "Host names must be lowercase letters, digits and hyphens."
  }
}
