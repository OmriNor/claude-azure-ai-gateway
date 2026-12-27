output "gateway_hostname" {
  description = "Default HTTPS hostname of the swc gateway."
  value       = module.gateway["swc"].hostname
}

output "regional_gateways" {
  description = "Native gateway endpoints and alias scopes by region, independent of DNS cutover."
  value = {
    for region, gateway in module.gateway : region => {
      id        = gateway.gateway_id
      hostname  = gateway.hostname
      alias_ids = gateway.alias_ids
    }
  }
}

output "gateway_id" {
  value = module.gateway["swc"].gateway_id
}

output "foundry_account_ids" {
  value = { for k, a in data.azapi_resource.account : k => a.resource_id }
}

output "foundry_deployment_ids" {
  description = "Deployment ARM IDs keyed by \"<region>/<deployment_name>\"."
  value       = { for k, d in data.azapi_resource.deployment : k => d.resource_id }
}

output "alias_ids" {
  description = "Alias resource IDs keyed by alias key."
  value       = module.gateway["swc"].alias_ids
}

output "alias_names" {
  description = "Client-facing alias names keyed by alias key."
  value       = module.gateway["swc"].alias_names
}

output "stable_keys" {
  description = "Fixed region, deployment and alias keys used in resource addresses."
  value = {
    foundry     = sort(keys(data.azapi_resource.account))
    gateway     = sort(keys(module.gateway))
    deployments = sort(keys(local.deployments))
    aliases     = sort(keys(var.aliases))
  }
}

output "resource_group_id" {
  description = "The one place that decides the group: the created group ID, or the supplied existing ID."
  value       = module.shared.resource_group_id
}

output "shared_resources" {
  description = "Plan-time facts about the shared layer. No secrets."
  value       = module.shared.summary
}

output "module_addresses" {
  description = "Stable gateway and account binding keys. HA adds keys without renaming existing instances."
  value = {
    shared  = ["shared"]
    gateway = sort(keys(module.gateway))
    access  = sort(keys(module.access))
  }
}

output "edge_resources_planned" {
  description = "Public IPs, Application Gateways, Traffic Manager profile and endpoints."
  value       = local.edge_resources_planned
}
