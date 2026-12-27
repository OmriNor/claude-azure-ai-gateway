output "resource_group_id" {
  description = "Created group ID, or the supplied existing group ID."
  value       = var.create_resource_group ? azurerm_resource_group.this[0].id : var.resource_group_id
}

output "summary" {
  description = "Plan-time facts that never contain a secret."
  value = {
    resource_group_created = length(azurerm_resource_group.this) == 1
  }
}
