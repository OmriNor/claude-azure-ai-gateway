# Connect an existing Application Insights component

Both topologies require an existing Application Insights component linked to a Log Analytics workspace. Set `application_insights_id` in `infra/terraform.tfvars` to the component's resource ID in the gateway subscription. The component can use a different resource group. Do not pass a workspace ID or connection string.

```hcl
application_insights_id = "/subscriptions/<id>/resourceGroups/<group>/providers/Microsoft.Insights/components/<name>"
```

The [gateway module](../infra/modules/gateway/monitoring.tf) reads the component's OpenTelemetry Protocol (OTLP) endpoints through AzAPI. Terraform manages the [workspace exporter](https://learn.microsoft.com/azure/templates/microsoft.apimanagement/2026-11-01/aigateways/workspaces/telemetryexporters) and grants the gateway identity `Monitoring Metrics Publisher` on the component's data collection rule. It does not manage the component or Log Analytics workspace.

If an older state still lists the exporter and publisher role at the root, move both addresses before you apply. Skip these commands if `terraform -chdir=infra state list` already shows both resources under `module.gateway["swc"]`.

```sh
terraform -chdir=infra state mv 'azapi_resource.application_insights["swc"]' 'module.gateway["swc"].azapi_resource.application_insights'
terraform -chdir=infra state mv 'azurerm_role_assignment.telemetry_publisher["swc"]' 'module.gateway["swc"].azurerm_role_assignment.telemetry_publisher'
```

The legacy `ApplicationInsights` exporter does not activate the gateway's OTLP signals. Follow [Microsoft's gateway monitoring lab](https://github.com/Azure/aigateway/tree/052fdc0cbf4ba020bc773b5cefc2e0ac67e00f6d/labs/13-monitoring/infra) to prepare the destination:

1. Register `Microsoft.Monitor` in the component subscription if necessary. Enable `AzureMonitorWorkspaceIngestionMode` on the existing component. Azure creates a managed Azure Monitor workspace, data collection endpoint and rule.
2. Wait for `DataCollectionRuleResourceId`, `OTLPMetricsEndpoint`, `OTLPLogsEndpoint` and `OTLPTracesEndpoint` on the component. Terraform stops if any are missing.
3. Review the plan. Exporter type is immutable. For migration, approve the removal of the legacy exporter before creating `appinsights` with type `OpenTelemetry`. Never approve a gateway replacement. Allow the publisher role to propagate.
4. Verify the three signal endpoints and managed identity audience `https://monitor.azure.com`. Do not supply a connection string.

The exporter sets `payloadCapture` to `false`. It does not capture prompts, completions or tool inputs and outputs. To confirm delivery, send an authorized request and look for it in Application Insights after ingestion. A successful exporter deployment alone does not prove delivery.
