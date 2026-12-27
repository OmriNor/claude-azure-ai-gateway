variable "ha_edge" {
  description = "Leave null for regional gateways only. Supply dedicated subnets and one existing user-assigned managed identity that can read both listener certificate secrets. Confirm the probe reaches each local gateway before DNS cutover."
  default     = null
  type = object({
    public_hostname = string
    profile_name    = string
    identity_id     = string
    ttl             = number
    probe = object({
      path               = string
      status_code        = number
      interval           = number
      timeout            = number
      tolerated_failures = number
    })
    regions = map(object({
      subnet_id             = string
      certificate_secret_id = string
    }))
  })

  validation {
    condition     = var.ha_edge == null || var.mode == "ha"
    error_message = "Set ha_edge only in ha mode."
  }
}

locals {
  edge_enabled = var.mode == "ha" && var.ha_edge != null
  # One profile plus a public IP, listener gateway and endpoint per region.
  edge_resources_planned = local.edge_enabled ? 7 : 0
}

module "edge" {
  source = "./modules/edge"
  count  = local.edge_enabled ? 1 : 0

  resource_group_id = module.shared.resource_group_id
  public_hostname   = var.ha_edge.public_hostname
  profile_name      = var.ha_edge.profile_name
  ttl               = var.ha_edge.ttl
  probe             = var.ha_edge.probe
  regions = {
    for k, region in var.ha_edge.regions : k => merge(region, { identity_id = var.ha_edge.identity_id })
  }
  gateways = {
    for k, location in local.gateway_regions : k => {
      location = location
      hostname = module.gateway[k].hostname
    }
  }
}

output "edge_cname" {
  description = "Record for the DNS owner after separate cutover approval. Terraform does not publish it."
  value       = one(module.edge[*].cname)
}
