resource "azurerm_resource_group" "this" {
  count = var.create_resource_group ? 1 : 0

  name     = basename(var.resource_group_id)
  location = var.location

  lifecycle {
    prevent_destroy = true
  }
}
