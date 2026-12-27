terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "4.81.0"
    }
  }
}

locals {
  resource_group_name = split("/", var.resource_group_id)[4]
}

resource "azurerm_public_ip" "regional" {
  for_each = var.gateways

  name                = "${var.profile_name}-${each.key}-pip"
  resource_group_name = local.resource_group_name
  location            = each.value.location
  sku                 = "Standard"
  allocation_method   = "Static"
  domain_name_label   = "${var.profile_name}-${each.key}"

  lifecycle {
    # Azure can set this tag on allocation. Removing it replaces the address.
    ignore_changes = [ip_tags["FirstPartyUsage"]]
  }
}

resource "azurerm_application_gateway" "regional" {
  for_each = var.gateways

  name                = "${var.profile_name}-${each.key}-agw"
  resource_group_name = local.resource_group_name
  location            = each.value.location

  sku {
    name     = "Standard_v2"
    tier     = "Standard_v2"
    capacity = 2
  }
  global {
    request_buffering_enabled  = false
    response_buffering_enabled = false
  }
  gateway_ip_configuration {
    name      = "dedicated"
    subnet_id = var.regions[each.key].subnet_id
  }
  frontend_ip_configuration {
    name                 = "public"
    public_ip_address_id = azurerm_public_ip.regional[each.key].id
  }
  frontend_port {
    name = "https"
    port = 443
  }
  identity {
    type         = "UserAssigned"
    identity_ids = [var.regions[each.key].identity_id]
  }
  ssl_certificate {
    name                = "listener"
    key_vault_secret_id = var.regions[each.key].certificate_secret_id
  }
  http_listener {
    name                           = "https"
    frontend_ip_configuration_name = "public"
    frontend_port_name             = "https"
    protocol                       = "Https"
    host_name                      = var.public_hostname
    require_sni                    = true
    ssl_certificate_name           = "listener"
  }

  backend_address_pool {
    name  = "local"
    fqdns = [each.value.hostname]
  }
  backend_http_settings {
    name                                 = "native"
    protocol                             = "Https"
    port                                 = 443
    host_name                            = each.value.hostname
    sni_name                             = each.value.hostname
    sni_validation_enabled               = true
    certificate_chain_validation_enabled = true
    cookie_based_affinity                = "Disabled"
    request_timeout                      = 3600
    probe_name                           = "health"
  }
  probe {
    name                                      = "health"
    protocol                                  = "Https"
    pick_host_name_from_backend_http_settings = true
    path                                      = var.probe.path
    interval                                  = var.probe.interval
    timeout                                   = var.probe.timeout
    unhealthy_threshold                       = var.probe.tolerated_failures + 1
    match {
      status_code = [tostring(var.probe.status_code)]
    }
  }
  # No header rewrites: pass the client's Authorization header to the AI Gateway.
  request_routing_rule {
    name                       = "regional"
    priority                   = 100
    rule_type                  = "Basic"
    http_listener_name         = "https"
    backend_address_pool_name  = "local"
    backend_http_settings_name = "native"
  }
}

resource "azurerm_traffic_manager_profile" "edge" {
  name                   = var.profile_name
  resource_group_name    = local.resource_group_name
  traffic_routing_method = "Performance"
  dns_config {
    relative_name = var.profile_name
    ttl           = var.ttl
  }
  monitor_config {
    protocol                     = "HTTPS"
    port                         = 443
    path                         = var.probe.path
    interval_in_seconds          = var.probe.interval
    timeout_in_seconds           = var.probe.timeout
    tolerated_number_of_failures = var.probe.tolerated_failures
    expected_status_code_ranges  = ["${var.probe.status_code}-${var.probe.status_code}"]
    custom_header {
      name  = "Host"
      value = var.public_hostname
    }
  }
}

resource "azurerm_traffic_manager_azure_endpoint" "regional" {
  for_each = var.gateways

  name               = each.key
  profile_id         = azurerm_traffic_manager_profile.edge.id
  target_resource_id = azurerm_public_ip.regional[each.key].id

  depends_on = [azurerm_application_gateway.regional]
}

output "cname" {
  value = {
    name   = var.public_hostname
    target = azurerm_traffic_manager_profile.edge.fqdn
    ttl    = var.ttl
  }
}
