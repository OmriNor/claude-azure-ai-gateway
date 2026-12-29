variable "application_insights_id" {
  description = "ARM ID of an existing OTLP-enabled Application Insights component linked to Log Analytics in the gateway subscription."
  type        = string
  nullable    = false

  validation {
    condition = try(
      can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Insights/components/[^/]+$", var.application_insights_id)) &&
      lower(split("/", var.application_insights_id)[2]) == lower(coalesce(var.subscription_id, split("/", var.resource_group_id)[2])),
      false
    )
    error_message = "Use a full Application Insights component ID in the gateway subscription."
  }
}

variable "mode" {
  type        = string
  description = "Use single for Sweden Central or ha for both regional gateways. Configure ha_edge separately for public routing."

  validation {
    condition     = var.mode != null && (var.mode == "single" || var.mode == "ha")
    error_message = "mode must be exactly \"single\" or \"ha\" (case sensitive, no spaces)."
  }
}

variable "east_us_gateway_name" {
  description = "Distinct East US gateway name. Required in ha mode."
  type        = string
  default     = null

  validation {
    condition = var.mode != "ha" || (
      can(regex("^[a-z0-9][a-z0-9-]{1,22}[a-z0-9]$", var.east_us_gateway_name)) &&
      var.east_us_gateway_name != var.gateway_name
    )
    error_message = "In ha mode, set east_us_gateway_name to a distinct 3-24 character gateway name."
  }
}

variable "subscription_id" {
  type        = string
  description = "AzureRM subscription. Defaults to the subscription in resource_group_id."
  default     = null
  nullable    = true

  validation {
    condition     = !strcontains(jsonencode(var.subscription_id), "REPLACE-")
    error_message = "For subscription_id, replace the example values before planning."
  }
}

variable "resource_group_id" {
  type        = string
  description = "ARM ID of the existing resource group that holds the gateway."

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+$", var.resource_group_id))
    error_message = "resource_group_id must look like /subscriptions/<id>/resourceGroups/<name>."
  }

  validation {
    condition     = !strcontains(jsonencode(var.resource_group_id), "REPLACE-")
    error_message = "For resource_group_id, replace the example values before planning."
  }
}

variable "create_resource_group" {
  type        = bool
  nullable    = false
  description = "true: Terraform creates the group named by resource_group_id (location from shared_location, else swedencentral). false: resource_group_id is an existing group. No default: the operator must choose."
}

variable "shared_location" {
  type        = string
  default     = null
  description = "Location of the optional resource group. Null uses swedencentral."

  validation {
    condition     = !strcontains(jsonencode(var.shared_location), "REPLACE-")
    error_message = "For shared_location, replace the example values before planning."
  }
}

variable "foundry" {
  type = map(object({
    account_id = string
  }))
  nullable    = false
  description = <<-EOT
    Existing Foundry accounts, keyed by fixed region key: exactly `swc` (swedencentral) and `eus` (eastus).
    `account_id` is the account ARM ID. Terraform reads the account and its deployments. It does not manage them.
  EOT

  validation {
    condition     = toset(keys(var.foundry)) == toset(["swc", "eus"])
    error_message = "foundry keys must be exactly swc and eus."
  }

  validation {
    condition     = alltrue([for f in values(var.foundry) : can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.CognitiveServices/accounts/[a-z0-9][a-z0-9_.-]{1,63}$", f.account_id))])
    error_message = "Each account_id must look like /subscriptions/<id>/resourceGroups/<name>/providers/Microsoft.CognitiveServices/accounts/<account>."
  }

  validation {
    condition     = try(length(distinct([for f in values(var.foundry) : lower(f.account_id)])) == length(var.foundry), false)
    error_message = "account_id must be different for each foundry key."
  }

  validation {
    condition     = !strcontains(jsonencode(var.foundry), "REPLACE-")
    error_message = "For foundry, replace the example values before planning."
  }
}

variable "gateway_name" {
  type        = string
  description = "Name of the dedicated AI Gateway."

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,22}[a-z0-9]$", var.gateway_name))
    error_message = "gateway_name must be 3-24 lower-case letters, digits or hyphens, starting and ending with a letter or digit."
  }

  validation {
    condition     = !strcontains(jsonencode(var.gateway_name), "REPLACE-")
    error_message = "For gateway_name, replace the example values before planning."
  }
}

variable "cost_limit" {
  description = "Optional USD budget per Entra identity on each gateway's default workspace. Set it on the first deployment or later. Null leaves workspace policies unchanged."
  type = object({
    amount         = number
    period         = string
    overrides_file = optional(string)
  })
  default = null

  validation {
    condition = try(var.cost_limit.overrides_file, null) == null ? true : try(
      alltrue([for entries in [jsondecode(file(var.cost_limit.overrides_file))] :
        can(tolist(entries)) &&
        length(distinct([for entry in entries : lower(entry.object_id)])) == length(entries) &&
        alltrue([for entry in entries :
          toset(keys(entry)) == toset(["amount", "object_id", "type"]) &&
          contains(["user", "group"], entry.type) &&
          can(regex("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", entry.object_id)) &&
          entry.amount == floor(entry.amount) && entry.amount > 0
        ])
      ]), false
    )
    error_message = "Set cost_limit.overrides_file to a readable JSON array. Each entry needs type (user or group), a unique Entra object_id (GUID) and a positive whole-dollar amount."
  }
}

variable "aliases" {
  type = map(object({
    name     = string
    backends = map(string)
  }))
  description = <<-EOT
    Client-facing model aliases keyed by a stable alias key. `name` is the model name clients send (case sensitive).
    `backends` maps each region key (exactly swc and eus) to the name of an existing deployment in that account.
    Aliases can share a deployment.
    Example: { chat = { name = "claude-chat", backends = { swc = "claude-large", eus = "claude-large" } },
               fast = { name = "claude-fast", backends = { swc = "claude-small", eus = "claude-small" } } }
  EOT

  validation {
    condition     = length(var.aliases) > 0
    error_message = "aliases must define at least one alias. An empty map is not accepted."
  }

  validation {
    condition     = alltrue([for k in keys(var.aliases) : can(regex("^[a-z0-9][a-z0-9-]{0,31}$", k))])
    error_message = "Alias keys must be 1-32 lower-case letters, digits or hyphens and start with a letter or digit."
  }

  validation {
    condition     = alltrue([for a in values(var.aliases) : can(regex("^[a-zA-Z0-9_.-]+$", a.name))])
    error_message = "Each alias name must be non-empty and use only letters, digits, underscore, dot or hyphen."
  }

  validation {
    condition     = length(distinct([for a in values(var.aliases) : lower(a.name)])) == length(var.aliases)
    error_message = "Alias names must be unique across aliases (case-insensitive). Two alias keys must not share one name."
  }

  validation {
    condition     = alltrue([for a in values(var.aliases) : toset(keys(a.backends)) == toset(["swc", "eus"])])
    error_message = "Each alias must have exactly two backends, keyed swc and eus."
  }

  validation {
    condition = alltrue([
      for a in values(var.aliases) : alltrue([
        for d in values(a.backends) : can(regex("^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}$", d))
      ])
    ])
    error_message = "Each alias backend must be a deployment name: 1-64 letters, digits, underscores, dots or hyphens, starting with a letter or digit."
  }

  validation {
    condition = alltrue([
      for r in ["swc", "eus"] :
      length(distinct(compact([for a in values(var.aliases) : lookup(a.backends, r, "")]))) ==
      length(distinct(compact([for a in values(var.aliases) : lower(lookup(a.backends, r, ""))])))
    ])
    error_message = "Spell each deployment name with the same letter case in all aliases of a region."
  }

  validation {
    condition     = !strcontains(jsonencode(var.aliases), "REPLACE-")
    error_message = "For aliases, replace the example values before planning."
  }
}

variable "workspace_name" {
  type        = string
  description = "Gateway workspace name."
  default     = "default"

  validation {
    condition     = !strcontains(jsonencode(var.workspace_name), "REPLACE-")
    error_message = "For workspace_name, replace the example values before planning."
  }
}

variable "outbound_audience" {
  type        = string
  description = "Entra audience the gateway requests for Foundry calls."

  validation {
    condition     = !strcontains(jsonencode(var.outbound_audience), "REPLACE-")
    error_message = "For outbound_audience, replace the example values before planning."
  }
}

variable "foundry_role_name" {
  type        = string
  description = "Role granted to the gateway identity on each Foundry account."

  validation {
    condition     = !contains(["Owner", "Contributor", "User Access Administrator"], var.foundry_role_name)
    error_message = "foundry_role_name must not be Owner, Contributor or User Access Administrator."
  }

  validation {
    condition     = !strcontains(jsonencode(var.foundry_role_name), "REPLACE-")
    error_message = "For foundry_role_name, replace the example values before planning."
  }
}

variable "model_endpoints" {
  type = list(object({
    api  = string
    path = string
  }))
  description = "Optional model endpoint overrides (endpoints[].api and .path). Empty omits the endpoints field."
  default     = []
  nullable    = false

  validation {
    condition     = !strcontains(jsonencode(var.model_endpoints), "REPLACE-")
    error_message = "For model_endpoints, replace the example values before planning."
  }
}

variable "supported_endpoints" {
  type        = list(string)
  description = "API paths that the registered models support."

  validation {
    condition     = !strcontains(jsonencode(var.supported_endpoints), "REPLACE-")
    error_message = "For supported_endpoints, replace the example values before planning."
  }
}

variable "provider_endpoint_url_override" {
  type        = map(string)
  description = "Optional per-region-key override of the provider endpoint URL."
  default     = {}

  validation {
    condition     = !strcontains(jsonencode(var.provider_endpoint_url_override), "REPLACE-")
    error_message = "For provider_endpoint_url_override, replace the example values before planning."
  }
}

variable "backend_priorities" {
  type        = map(number)
  description = "Alias backend priority per region key. A lower number is preferred. The default prefers Sweden Central (project rule). Unverified assumption A4."
  default = {
    swc = 0
    eus = 1
  }

  validation {
    condition     = toset(keys(var.backend_priorities)) == toset(["swc", "eus"])
    error_message = "backend_priorities must have exactly the keys swc and eus."
  }

  validation {
    condition     = alltrue([for p in values(var.backend_priorities) : p != null && p >= 0 && p == floor(p)])
    error_message = "backend_priorities values must be whole numbers of at least 0."
  }

  validation {
    condition     = length(distinct(values(var.backend_priorities))) == length(var.backend_priorities)
    error_message = "backend_priorities values must be distinct."
  }

  validation {
    condition     = try(var.backend_priorities["swc"] < var.backend_priorities["eus"], false)
    error_message = "swc must have a lower priority number than eus (Sweden Central is preferred)."
  }
}

variable "alias_failures" {
  type        = any
  description = "Optional alias failures list. Null omits it."
  default     = null

  validation {
    condition     = !strcontains(jsonencode(var.alias_failures), "REPLACE-")
    error_message = "For alias_failures, replace the example values before planning."
  }
}

variable "alias_selection_order" {
  type        = list(string)
  description = "Optional alias selectionOrder. Null omits it."
  default     = null

  validation {
    condition     = !strcontains(jsonencode(var.alias_selection_order), "REPLACE-")
    error_message = "For alias_selection_order, replace the example values before planning."
  }
}

variable "alias_max_retry_attempts" {
  type        = number
  description = "Optional alias maxRetryAttempts. Null omits it."
  default     = null
}
