# Resolve memberships once for all regional gateway instances.
locals {
  budget_file   = try(var.cost_limit.overrides_file, null)
  budget_rules  = local.budget_file == null ? [] : tolist(jsondecode(file(local.budget_file)))
  budget_groups = [for entry in local.budget_rules : entry if entry.type == "group"]
  budget_users  = { for entry in local.budget_rules : lower(entry.object_id) => entry.amount if entry.type == "user" }
}

data "azuread_group" "budget" {
  for_each                   = toset([for group in local.budget_groups : lower(group.object_id)])
  object_id                  = each.key
  include_transitive_members = true
}

locals {
  # merge keeps the last amount. Reverse groups so the first group wins, then apply users.
  group_budgets = [for group in reverse(local.budget_groups) : {
    for member in data.azuread_group.budget[lower(group.object_id)].members : lower(member) => group.amount
  }]
  budget_overrides = local.budget_file == null ? null : merge(concat(local.group_budgets, [local.budget_users])...)
  gateway_cost_limit = var.cost_limit == null ? null : {
    amount    = var.cost_limit.amount
    period    = var.cost_limit.period
    overrides = local.budget_overrides
  }
}
