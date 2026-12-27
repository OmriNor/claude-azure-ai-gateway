output "gateway_id" {
  value = azapi_resource.gateway.id
}

output "principal_id" {
  value = azapi_resource.gateway.identity[0].principal_id
}

output "hostname" {
  value = try(azapi_resource.gateway.output.properties.frontend.defaultHostname, null)
}

output "alias_ids" {
  description = "Alias resource IDs keyed by alias key."
  value       = { for k, a in azapi_resource.alias : k => a.id }
}

output "alias_names" {
  description = "Client-facing alias names keyed by alias key."
  value       = { for k, a in azapi_resource.alias : k => a.name }
}

output "alias_backend_models" {
  description = "Per alias key: ordered backends (gateway model ID and priority)."
  value       = local.backend_models
}

output "model_ids" {
  value = { for k, m in azapi_resource.model : k => m.id }
}
