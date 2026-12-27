# Architecture

Both deployment modes use existing Microsoft Foundry accounts in Sweden Central and East US because both regions support Anthropic Claude models. Each gateway prefers Sweden Central for inference and uses East US for failover.

The `mode` variable in the [Terraform root module](../infra/main.tf) controls gateway placement. `single` deploys one AI Gateway in Sweden Central. `ha` adds a second AI Gateway in East US.

## Ownership

Terraform owns the gateway layer. It reads the Foundry layer and does not change it.

| Item | Owner | Source |
| --- | --- | --- |
| Foundry accounts and model deployments | Outside Terraform. Terraform only reads them with `data "azapi_resource"`. | [infra/main.tf](../infra/main.tf) |
| Resource group | Terraform creates it only if `create_resource_group` is true. It has `prevent_destroy`. | [infra/modules/shared/main.tf](../infra/modules/shared/main.tf) |
| AI Gateway, Foundry provider, models, aliases | Terraform, in the `gateway` module. | [infra/modules/gateway/main.tf](../infra/modules/gateway/main.tf) |
| Role assignments | Terraform, in the `access` module. | [infra/modules/access/main.tf](../infra/modules/access/main.tf) |
| Telemetry exporter and its publisher role | The `gateway` module. It needs an existing Application Insights component that is linked to Log Analytics. | [infra/modules/gateway/monitoring.tf](../infra/modules/gateway/monitoring.tf) |
| Public DNS record | The DNS owner. Terraform outputs `edge_cname` and does not publish it. | [infra/edge.tf](../infra/edge.tf) |

The `foundry` variable must have exactly the keys `swc` (swedencentral) and `eus` (eastus). A postcondition on each account rejects any other location. Each gateway uses the `Microsoft.ApiManagement/aigateways` resource type, and the source comments state that it is not an API Management service.

## Identity boundaries

Gateway access and caller access use separate permissions.

1. The gateway has a system-assigned identity. The `access` module gives it one role on each Foundry account, scoped to that account. The variable `foundry_role_name` rejects Owner, Contributor, and User Access Administrator. The module creates no key and no secret.
2. The gateway requests tokens for `outbound_audience` when it calls Foundry. The provider resource uses `managedIdentity` authentication, not a key.
3. Callers sign in with Entra. The access administrator grants `AI Gateway Models User` on each required alias on each gateway. Terraform outputs the alias IDs but does not assign caller roles.

The gateway identity has a second role, `Monitoring Metrics Publisher`, on the data collection rule of Application Insights. In `ha` mode, a separate user-assigned identity that you supply (`ha_edge.identity_id`) lets each Application Gateway read its listener certificate from Key Vault. Terraform does not create that identity or the certificates.

## Model routing and edge routing

Model routing happens inside each gateway. Edge routing happens in front of the gateways. The two do not share state.

Model routing:

- A client sends an alias name as the model name.
- Each alias lists two backend models, one for `swc` and one for `eus`. Each backend points at a gateway model, and each gateway model points at a Foundry deployment.
- The `backend_priorities` variable sets the order. A lower number is preferred. A validation rule requires `swc` to have the lower number, so Sweden Central is the first choice.
- The variables `alias_failures`, `alias_selection_order`, and `alias_max_retry_attempts` are optional. If you leave them null, the gateway uses its own defaults.

Edge routing exists only in `ha` mode with `ha_edge` set ([infra/modules/edge/main.tf](../infra/modules/edge/main.tf)):

```text
DNS:   client resolver -> Traffic Manager -> regional public IP
HTTPS: client -> regional Application Gateway -> local AI Gateway -> selected Foundry account
```

Traffic Manager answers DNS queries and probes each region with `ha_edge.probe`. It does not proxy requests. Each Application Gateway terminates TLS for `public_hostname` and forwards HTTPS to its local AI Gateway without a configured `Authorization` rewrite. Either AI Gateway can select a Foundry account in either region.

## Streaming limits

Source settings that affect streaming responses:

- The Application Gateway sets `request_buffering_enabled` and `response_buffering_enabled` to false, so events can pass through as they arrive.
- The backend HTTP setting has `request_timeout = 3600` (seconds) and no cookie affinity.
- The Application Gateway SKU is `Standard_v2` with capacity 2.

Both regional listeners and the Traffic Manager route returned HTTP 200 for HTTPS status requests. Stream requests went directly to the AI Gateway.

## Validation limits

Three short, concurrent Haiku streams completed through the native gateway. A trace identified the Sweden Central Foundry account. HTTPS status responses do not prove that inference works through both listeners.

Before production use, confirm these behaviors in your environment:

- Long streams reach clients through each Application Gateway without buffering under load.
- If one regional endpoint fails, Traffic Manager directs new connections to the other region after DNS caches expire. The recovered endpoint returns to service.
- If Sweden Central cannot serve a model request, eligible requests reach East US without replaying partial streams.
- Each gateway rejects anonymous, unauthorized and key-only requests. Authorized users and workloads can renew their tokens.
- If you enable cost limits, the gateway enforces them.

The Claude route, token audience and omission of explicit model endpoints follow a public GitHub sample. Confirm service support before deployment. The [monitoring configuration](monitoring.md) does not include alerts or certificate expiry checks.
