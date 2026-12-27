provider "azapi" {}

provider "azurerm" {
  features {}
  subscription_id = coalesce(var.subscription_id, split("/", var.resource_group_id)[2])
}

locals {
  # Fixed region of each Foundry key. The account postcondition rejects any other location.
  locations = { swc = "swedencentral", eus = "eastus" }

  gateway_regions = { for k, location in local.locations : k => location if k == "swc" || var.mode == "ha" }
  # Keep the original account-only keys for the Sweden Central gateway.
  bindings = {
    for pair in setproduct(keys(local.gateway_regions), keys(var.foundry)) :
    (pair[0] == "swc" ? pair[1] : "${pair[0]}/${pair[1]}") => { gateway = pair[0], account = pair[1] }
  }

  # One entry per "<region>/<deployment_name>" that any alias uses. Aliases can share a deployment.
  deployments = merge([for alias in var.aliases : {
    for region, name in alias.backends : "${region}/${name}" => { region = region, name = name }
  }]...)
}

# Both regions use the same shared resources.
module "shared" {
  source = "./modules/shared"

  create_resource_group = var.create_resource_group
  resource_group_id     = var.resource_group_id
  location              = coalesce(var.shared_location, local.locations["swc"])
}

# Foundry accounts and deployments already exist. Terraform only reads them.
data "azapi_resource" "account" {
  for_each = var.foundry

  type                   = "Microsoft.CognitiveServices/accounts@2025-10-01-preview"
  resource_id            = each.value.account_id
  response_export_values = ["properties.endpoint", "location"]

  lifecycle {
    postcondition {
      condition     = try(lower(replace(self.output.location, " ", "")) == local.locations[each.key], false)
      error_message = "The swc account must be in swedencentral and the eus account must be in eastus."
    }
  }
}

data "azapi_resource" "deployment" {
  for_each = local.deployments

  type                   = "Microsoft.CognitiveServices/accounts/deployments@2025-10-01-preview"
  resource_id            = "${var.foundry[each.value.region].account_id}/deployments/${each.value.name}"
  response_export_values = ["properties.model"]
}

module "gateway" {
  source   = "./modules/gateway"
  for_each = local.gateway_regions

  location                = each.value
  resource_group_id       = module.shared.resource_group_id
  gateway_name            = each.key == "swc" ? var.gateway_name : var.east_us_gateway_name
  application_insights_id = var.application_insights_id
  aliases                 = var.aliases
  cost_limit              = local.gateway_cost_limit
  workspace_name          = var.workspace_name
  outbound_audience       = var.outbound_audience
  model_endpoints         = var.model_endpoints

  supported_endpoints            = var.supported_endpoints
  provider_endpoint_url_override = var.provider_endpoint_url_override
  backend_priorities             = var.backend_priorities
  alias_failures                 = var.alias_failures
  alias_selection_order          = var.alias_selection_order
  alias_max_retry_attempts       = var.alias_max_retry_attempts

  foundry = {
    for r, a in data.azapi_resource.account : r => {
      account_id       = a.resource_id
      account_endpoint = a.output.properties.endpoint
      deployments = {
        for key, d in local.deployments : d.name => {
          deployment_id   = data.azapi_resource.deployment[key].resource_id
          model_name      = data.azapi_resource.deployment[key].output.properties.model.name
          model_version   = data.azapi_resource.deployment[key].output.properties.model.version
          deployment_name = d.name
        } if d.region == r
      }
    }
  }
}

module "access" {
  source   = "./modules/access"
  for_each = local.bindings

  account_id   = data.azapi_resource.account[each.value.account].resource_id
  principal_id = module.gateway[each.value.gateway].principal_id
  role_name    = var.foundry_role_name
}
