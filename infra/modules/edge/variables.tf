variable "resource_group_id" {
  type     = string
  nullable = false
}

variable "profile_name" {
  description = "Globally unique Traffic Manager label and prefix for regional public IP labels."
  type        = string
  nullable    = false
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,57}[a-z0-9]$", var.profile_name))
    error_message = "Use a 3-59 character lowercase DNS label starting with a letter."
  }
}

variable "public_hostname" {
  type     = string
  nullable = false
  validation {
    condition     = length(var.public_hostname) <= 253 && can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$", var.public_hostname))
    error_message = "Supply the shared lowercase DNS hostname without a scheme, wildcard or path."
  }
}

variable "ttl" {
  type     = number
  nullable = false
  validation {
    condition     = var.ttl == floor(var.ttl) && var.ttl >= 1 && var.ttl <= 2147483647
    error_message = "Set a positive whole number of seconds for the DNS TTL."
  }
}

variable "probe" {
  description = "Verified anonymous health GET, not an inference or authentication route. Times are in seconds."
  nullable    = false
  type = object({
    path               = string
    status_code        = number
    interval           = number
    timeout            = number
    tolerated_failures = number
  })
  validation {
    condition = try(
      can(regex("^/([a-zA-Z0-9_-]+/)*(health|healthz|ready|readyz|readiness|status)(-[a-zA-Z0-9_-]+)?/?$", var.probe.path)) &&
      var.probe.status_code == floor(var.probe.status_code) && var.probe.status_code >= 200 && var.probe.status_code <= 299,
      false
    )
    error_message = "Specify a health, readiness or status path without query parameters and one exact 2xx response code."
  }
  validation {
    condition = try(
      var.probe.timeout == floor(var.probe.timeout) &&
      ((var.probe.interval == 10 && var.probe.timeout >= 5 && var.probe.timeout <= 9) ||
      (var.probe.interval == 30 && var.probe.timeout >= 5 && var.probe.timeout <= 10)) &&
      contains([0, 1, 2, 3, 4, 5, 6, 7, 8, 9], var.probe.tolerated_failures),
      false
    )
    error_message = "Use a 10s interval with a 5-9s timeout or 30s with 5-10s. Tolerate 0-9 failures."
  }
}

variable "regions" {
  nullable = false
  type = map(object({
    subnet_id             = string
    identity_id           = string
    certificate_secret_id = string
  }))
  validation {
    condition = try(
      keys(var.regions) == tolist(["eus", "swc"]) &&
      length(distinct([for r in values(var.regions) : lower(r.subnet_id)])) == 2 &&
      length(distinct([for r in values(var.regions) : lower(r.identity_id)])) == 1 &&
      alltrue([for r in values(var.regions) :
        can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Network/virtualNetworks/[^/]+/subnets/[^/]+$", r.subnet_id)) &&
        can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.ManagedIdentity/userAssignedIdentities/[^/]+$", r.identity_id)) &&
        can(regex("^https://[a-zA-Z0-9-]+\\.vault\\.azure\\.net/secrets/[a-zA-Z0-9-]+(/[a-fA-F0-9]{32})?/?$", r.certificate_secret_id))
      ]), false
    )
    error_message = "Use the same user-assigned managed identity resource ID for swc and eus. Supply a distinct subnet ID and a Key Vault certificate secret URI for each region."
  }
}

variable "gateways" {
  nullable = false
  type = map(object({
    location = string
    hostname = string
  }))
  validation {
    condition = try(
      length(var.gateways) == 2 && var.gateways.swc.location == "swedencentral" && var.gateways.eus.location == "eastus" &&
      lower(var.gateways.swc.hostname) != lower(var.gateways.eus.hostname) &&
      alltrue([for g in values(var.gateways) : can(regex("^[a-zA-Z0-9.-]+\\.[a-zA-Z]+$", g.hostname)) && lower(g.hostname) != var.public_hostname]),
      false
    )
    error_message = "Require two distinct native gateway hostnames in Sweden Central and East US."
  }
}
