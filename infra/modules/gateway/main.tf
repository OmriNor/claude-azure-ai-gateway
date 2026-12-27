# Dedicated AI Gateway (Microsoft.ApiManagement/aigateways, stable 2026-11-01).
# This is NOT an API Management service.
locals {
  workspace_id = "${azapi_resource.gateway.id}/workspaces/${var.workspace_name}"
}

resource "azapi_resource" "gateway" {
  type      = "Microsoft.ApiManagement/aigateways@2026-11-01"
  name      = var.gateway_name
  parent_id = var.resource_group_id
  location  = var.location

  identity {
    type = "SystemAssigned"
  }

  body = {
    sku = { name = "Standard" }
    properties = {
      publicNetworkAccess = "Enabled"
    }
  }

  response_export_values = ["properties.frontend.defaultHostname"]
}

resource "azapi_resource" "provider" {
  for_each = var.foundry

  type      = "Microsoft.ApiManagement/aigateways/workspaces/modelProviders@2026-11-01"
  name      = each.key
  parent_id = local.workspace_id

  body = {
    properties = {
      modelProviderType = "Foundry"
      displayName       = "foundry-${each.key}"
      foundry = {
        endpoint    = { url = coalesce(lookup(var.provider_endpoint_url_override, each.key, null), "${trimsuffix(each.value.account_endpoint, "/")}/") }
        resourceIds = [each.value.account_id]
      }
      # Sibling of `foundry`, not nested inside it.
      authentication = {
        managedIdentity = { resource = var.outbound_audience }
      }
    }
  }
}

# Aliases that share a deployment use the same gateway model.
locals {
  models = merge([
    for region, f in var.foundry : {
      for dkey, d in f.deployments : "${region}/${dkey}" => merge(d, { region = region })
    }
  ]...)
}

resource "azapi_resource" "model" {
  for_each = local.models

  type      = "Microsoft.ApiManagement/aigateways/workspaces/modelProviders/models@2026-11-01"
  name      = each.value.deployment_name
  parent_id = azapi_resource.provider[each.value.region].id

  body = {
    properties = merge(
      {
        displayName = each.value.deployment_name # required by the embedded 2026-11-01 schema
        deployment = {
          resourceId   = each.value.deployment_id
          modelName    = each.value.model_name
          modelVersion = each.value.model_version
        }
        supportedEndpoints = var.supported_endpoints
      },
      length(var.model_endpoints) == 0 ? {} : { endpoints = [for e in var.model_endpoints : { api = e.api, path = e.path }] },
    )
  }
}

locals {
  # Per alias key: backend region keys ordered by priority number (lowest first, so Sweden first).
  # Keys are region keys, never list indexes.
  ordered_region_keys = {
    for ak, a in var.aliases : ak => [
      for s in sort([for r in keys(a.backends) : format("%010d|%s", var.backend_priorities[r], r)]) : split("|", s)[1]
    ]
  }

  # Each backend references a gateway model, not the Foundry deployment ID.
  backend_models = {
    for ak, a in var.aliases : ak => [
      for r in local.ordered_region_keys[ak] : {
        resourceId = azapi_resource.model["${r}/${a.backends[r]}"].id
        priority   = var.backend_priorities[r]
      }
    ]
  }

  alias_properties = {
    for ak, a in var.aliases : ak => merge(
      {
        aliasName     = a.name
        backendModels = local.backend_models[ak]
      },
      var.alias_selection_order == null ? {} : { selectionOrder = var.alias_selection_order },
      var.alias_failures == null ? {} : { failures = var.alias_failures },
      var.alias_max_retry_attempts == null ? {} : { maxRetryAttempts = var.alias_max_retry_attempts },
    )
  }
}

resource "azapi_resource" "alias" {
  for_each = var.aliases

  type      = "Microsoft.ApiManagement/aigateways/workspaces/aliases@2026-11-01"
  name      = each.value.name
  parent_id = local.workspace_id

  body = {
    properties = local.alias_properties[each.key]
  }

  lifecycle {
    precondition {
      condition     = length(local.backend_models[each.key]) == 2
      error_message = "Each alias must have exactly two backends (swc and eus)."
    }
  }
}
