variable "application_insights_id" {
  type     = string
  nullable = false
}

variable "location" {
  type = string
}

variable "resource_group_id" {
  type = string
}

variable "gateway_name" {
  type = string
}

variable "aliases" {
  type = map(object({
    name     = string
    backends = map(string)
  }))
}

variable "cost_limit" {
  type = object({
    amount    = number
    period    = string
    overrides = optional(map(number))
  })
  default = null

  validation {
    condition = var.cost_limit == null ? true : try(
      var.cost_limit.amount > 0 && floor(var.cost_limit.amount) == var.cost_limit.amount &&
      contains(["hour", "day", "week", "month", "year"], var.cost_limit.period), false
    )
    error_message = "Set cost_limit.amount to a positive whole number of US dollars and cost_limit.period to hour, day, week, month or year."
  }

  validation {
    condition = try(var.cost_limit.overrides, null) == null ? true : alltrue([
      for oid, amount in var.cost_limit.overrides :
      can(regex("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", oid)) &&
      try(amount > 0 && amount == floor(amount), false)
    ])
    error_message = "Budget overrides require Entra object IDs and positive whole-dollar amounts."
  }
}

variable "workspace_name" {
  type = string
}

variable "outbound_audience" {
  type = string
}

variable "model_endpoints" {
  type = list(object({
    api  = string
    path = string
  }))
}

variable "supported_endpoints" {
  type = list(string)
}

# Existing accounts by region, with deployment metadata keyed by deployment name.
variable "foundry" {
  type = map(object({
    account_id       = string
    account_endpoint = string
    deployments = map(object({
      deployment_id   = string
      model_name      = string
      model_version   = string
      deployment_name = string
    }))
  }))
}

variable "provider_endpoint_url_override" {
  type    = map(string)
  default = {}
}

variable "backend_priorities" {
  type = map(number)
}

variable "alias_failures" {
  type    = any
  default = null
}

variable "alias_selection_order" {
  type    = list(string)
  default = null
}

variable "alias_max_retry_attempts" {
  type    = number
  default = null
}
