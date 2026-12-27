locals {
  cost_limit_id = uuidv5("url", "${lower(local.workspace_id)}/costLimit")
}

data "azapi_resource" "workspace" {
  count                  = var.cost_limit == null ? 0 : 1
  type                   = "Microsoft.ApiManagement/aigateways/workspaces@2026-11-01"
  resource_id            = local.workspace_id
  response_export_values = ["properties.policies"]
}

# Azure creates the default workspace and accepts PATCH, not PUT, for its policies.
resource "azapi_resource_action" "cost_limit" {
  count       = var.cost_limit == null ? 0 : 1
  type        = "Microsoft.ApiManagement/aigateways/workspaces@2026-11-01"
  resource_id = local.workspace_id
  method      = "PATCH"
  headers     = { "If-Match" = "*" }

  body = {
    properties = {
      policies = [merge({
        type       = "costLimit"
        scope      = "workspace"
        id         = local.cost_limit_id
        amount     = var.cost_limit.amount
        period     = var.cost_limit.period
        counterKey = ["identity"]
        }, var.cost_limit.overrides == null ? {} : {
        overrides = [for oid, amount in var.cost_limit.overrides : {
          amount = amount
          claims = [
            { name = "tid", value = azapi_resource.gateway.identity[0].tenant_id },
            { name = "oid", value = oid }
          ]
        }]
      })]
    }
  }

  lifecycle {
    precondition {
      condition     = var.workspace_name == "default"
      error_message = "Gateway cost limits require the default workspace."
    }
    precondition {
      condition = alltrue([
        for p in try(data.azapi_resource.workspace[0].output.properties.policies, null)[*] :
        try(p.type == "costLimit" && p.id == local.cost_limit_id && alltrue([
          for rule in try(p.overrides, null)[*] :
          var.cost_limit.overrides != null &&
          length(rule.claims) == 2 &&
          one([for c in rule.claims : c.value if c.name == "tid"]) == azapi_resource.gateway.identity[0].tenant_id &&
          one([for c in rule.claims : c.value if c.name == "oid"]) != null
        ]), false)
      ])
      error_message = "Review existing workspace policies. Only the gateway budget and its same-tenant identity overrides can be replaced. Supply an overrides file to manage those entries."
    }
  }
}
