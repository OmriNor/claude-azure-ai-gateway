# AzureRM does not expose the component's OTLP endpoints or data collection rule.
data "azapi_resource" "insights" {
  type        = "Microsoft.Insights/components@2020-02-02"
  resource_id = var.application_insights_id
  response_export_values = [
    "properties.WorkspaceResourceId",
    "properties.DataCollectionRuleResourceId",
    "properties.OTLPMetricsEndpoint",
    "properties.OTLPLogsEndpoint",
    "properties.OTLPTracesEndpoint",
  ]

  lifecycle {
    postcondition {
      condition = try(
        can(regex("(?i)/providers/Microsoft\\.OperationalInsights/workspaces/[^/]+$", self.output.properties.WorkspaceResourceId)) &&
        can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Insights/dataCollectionRules/[^/]+$", self.output.properties.DataCollectionRuleResourceId)) &&
        alltrue([for signal in ["Metrics", "Logs", "Traces"] : startswith(self.output.properties["OTLP${signal}Endpoint"], "https://")]),
        false
      )
      error_message = "Link Application Insights to Log Analytics and enable OTLP ingestion. Wait for the data collection rule and three HTTPS endpoints before planning."
    }
  }
}

resource "azurerm_role_assignment" "telemetry_publisher" {
  scope                = data.azapi_resource.insights.output.properties.DataCollectionRuleResourceId
  role_definition_name = "Monitoring Metrics Publisher"
  principal_id         = azapi_resource.gateway.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azapi_resource" "application_insights" {
  type      = "Microsoft.ApiManagement/aigateways/workspaces/telemetryExporters@2026-11-01"
  name      = "appinsights"
  parent_id = local.workspace_id

  body = {
    properties = {
      telemetryExporterType = "OpenTelemetry"
      payloadCapture        = false
      authentication = {
        managedIdentity = { resource = "https://monitor.azure.com" }
      }
      openTelemetry = {
        metricsEndpoint = { url = data.azapi_resource.insights.output.properties.OTLPMetricsEndpoint }
        logsEndpoint    = { url = data.azapi_resource.insights.output.properties.OTLPLogsEndpoint }
        tracesEndpoint  = { url = data.azapi_resource.insights.output.properties.OTLPTracesEndpoint }
      }
    }
  }

  depends_on = [azurerm_role_assignment.telemetry_publisher]
}
