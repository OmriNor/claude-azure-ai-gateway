# Gateway identity -> Foundry account, scoped to the account only.
# Creates no key and no secret.
resource "azurerm_role_assignment" "foundry_invoke" {
  scope                = var.account_id
  principal_id         = var.principal_id
  role_definition_name = var.role_name
  principal_type       = "ServicePrincipal"

  lifecycle {
    precondition {
      condition     = can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", var.principal_id))
      error_message = "The gateway principal ID must be a GUID. An unknown or empty identity must not plan a grant."
    }
  }
}

output "role_scope" {
  value = azurerm_role_assignment.foundry_invoke.scope
}
