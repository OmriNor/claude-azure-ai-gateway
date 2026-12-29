# Configuration

Set the Terraform inputs declared in [`infra/variables.tf`](../infra/variables.tf) and [`infra/edge.tf`](../infra/edge.tf) in `infra/terraform.tfvars`. For Azure CLI authentication and `ARM_SUBSCRIPTION_ID`, see the [first deployment](../README.md#configure-and-deploy).

## Start from an example file

1. For a new deployment, copy [`infra/single.tfvars.example`](../infra/single.tfvars.example) to `infra/terraform.tfvars`. For an upgrade, compare the [HA example](../infra/ha.tfvars.example) with the existing file instead of overwriting it.
2. Replace every value that starts with `REPLACE-`. A validation rule stops the plan if one remains.

The Terraform version must be `>= 1.16, < 2.0`. The provider versions are pinned in [`infra/versions.tf`](../infra/versions.tf): `azuread` 3.10.0, `azapi` 2.14.0, `azurerm` 4.81.0.

## Required inputs

These inputs have no default. You must set each one.

| Variable | Type | Description |
|---|---|---|
| `mode` | string | `single` deploys the Sweden Central gateway only. `ha` deploys a gateway in Sweden Central and one in East US. The value is case sensitive. |
| `resource_group_id` | string | Full ARM ID of the resource group: `/subscriptions/<id>/resourceGroups/<name>`. |
| `create_resource_group` | bool | `true` makes Terraform create the group. `false` uses an existing group. |
| `application_insights_id` | string | Full ARM ID of an existing Application Insights component with OTLP enabled and linked to Log Analytics. It must be in the same subscription as the gateway. |
| `gateway_name` | string | Gateway name. 3 to 24 lower-case letters, digits, or hyphens. It must start and end with a letter or digit. |
| `foundry` | map | Existing Foundry accounts. The keys must be exactly `swc` (Sweden Central) and `eus` (East US). Each entry has an `account_id` (full ARM ID). The two IDs must differ. Terraform only reads these accounts and their deployments. |
| `aliases` | map | Model aliases that clients use. See [Aliases](#aliases). You need at least one. |
| `outbound_audience` | string | Entra audience that the gateway requests for Foundry calls. The examples use `https://cognitiveservices.azure.com/`. |
| `foundry_role_name` | string | Role that the gateway identity receives on each Foundry account. It must not be `Owner`, `Contributor`, or `User Access Administrator`. |
| `supported_endpoints` | list(string) | API paths that the registered models support. The examples use `["/anthropic/v1/messages"]`. |

## Conditional input

| Variable | Rule |
|---|---|
| `east_us_gateway_name` | Required when `mode = "ha"`. It must be 3 to 24 characters and different from `gateway_name`. In `single` mode, leave it unset. |

## Optional inputs

| Variable | Default | Description |
|---|---|---|
| `subscription_id` | `null` | Subscription for the `azurerm` provider. When null, Terraform uses the subscription in `resource_group_id`. |
| `shared_location` | `null` | Location of the resource group that Terraform creates. When null, it uses `swedencentral`. It has no effect if `create_resource_group` is `false`. |
| `workspace_name` | `"default"` | Gateway workspace name. `cost_limit` works only with `default`. |
| `cost_limit` | `null` | Spending limit per Entra identity. See [Budget](#budget). |
| `model_endpoints` | `[]` | List of `{ api, path }` overrides. An empty list omits the field. |
| `provider_endpoint_url_override` | `{}` | Map from region key to a provider endpoint URL. |
| `backend_priorities` | `{ swc = 0, eus = 1 }` | Priority per region key. A lower number is preferred. The values must be distinct whole numbers `>= 0`, and `swc` must be lower than `eus`. |
| `alias_failures` | `null` | Alias failure list. Null omits it. |
| `alias_selection_order` | `null` | List of strings for the alias `selectionOrder`. Null omits it. |
| `alias_max_retry_attempts` | `null` | Alias `maxRetryAttempts`. Null omits it. |
| `ha_edge` | `null` | Public routing for HA. See [HA prerequisites](#ha-prerequisites). |

## Aliases

Each key in `aliases` must be 1 to 32 lower-case letters, digits, or hyphens. Each entry has two fields:

- `name`: the model name that clients send. It is case sensitive and must be unique across aliases when you ignore case.
- `backends`: a map with exactly the keys `swc` and `eus`. Each value is the name of an existing deployment in that region's Foundry account.

Aliases can share a deployment. Use the same letter case for a deployment name in every alias of a region. Terraform does not create deployments, so each name must already exist.

## Budget

Set `cost_limit` on the first deployment or later to limit spending per Entra identity. For example, `cost_limit = { amount = 10, period = "month" }` sets a monthly limit of US$10. With the default value of `null`, Terraform sends no policy update. It does not clear a budget that Azure already stores.

| Field | Rule |
|---|---|
| `amount` | Positive whole number of US dollars. |
| `period` | One of `hour`, `day`, `week`, `month`, `year`. |
| `overrides_file` | Optional path to a JSON file with per-identity amounts. |

How the budget behaves:

- The limit applies to the default workspace and counts each caller identity separately across all aliases. In `ha` mode, both gateways receive the same limit.
- Terraform writes the limit as a workspace policy with a PATCH call. It requires `workspace_name = "default"`.
- For a new gateway, Azure creates the default workspace. Terraform reads its policies during the same apply. If it finds an unrelated policy, Terraform stops before writing the budget. Only the gateway budget and its same-tenant overrides can be replaced.
- An override file is a JSON array. Each entry has exactly `type` (`user` or `group`), `object_id` (a GUID, unique in the file), and `amount` (a positive whole number). See [`shared/cost-overrides.example.json`](../shared/cost-overrides.example.json).
- Terraform reads each group with its transitive members. If a person is in more than one group, the first group in the file wins. An entry of type `user` wins over any group.
- The group lookup uses the `azuread` provider, so the account that runs Terraform must be able to read those groups.

## HA prerequisites

HA has two parts. Setting `mode = "ha"` creates the two regional gateways only. Public routing is separate and starts only when `ha_edge` is set.

Before you set `mode = "ha"`:

- Set `east_us_gateway_name` to a name that differs from `gateway_name`.
- Make sure that the East US Foundry account is in `eastus` and the Sweden Central account is in `swedencentral`. A postcondition rejects other locations.
- Make sure that every alias has an existing deployment in both accounts.

Before you set `ha_edge` (it works only in `ha` mode):

- Create one user-assigned managed identity that can read both listener certificate secrets. Use its ID for `identity_id`.
- Create one dedicated subnet in each region.
- Store a certificate secret in Key Vault for each region. The URI must look like `https://<vault>.vault.azure.net/secrets/<name>`, with an optional 32-character version.
- Choose a DNS name for `public_hostname` and a globally unique `profile_name`.
- Make sure that the health probe reaches each gateway before you change DNS.

| `ha_edge` field | Rule |
|---|---|
| `public_hostname` | Lower-case DNS name without scheme, wildcard, or path. |
| `profile_name` | Traffic Manager label. 3 to 59 lower-case characters, starting with a letter. |
| `identity_id` | ARM ID of the user-assigned managed identity. |
| `ttl` | DNS TTL in seconds. A whole number from 1 to 2147483647. |
| `probe.path` | The last segment is `health`, `healthz`, `ready`, `readyz`, `readiness` or `status`, optionally followed by `-<suffix>` and a trailing slash. No query string. |
| `probe.status_code` | One exact 2xx code. |
| `probe.interval` and `probe.timeout` | Interval 10 with timeout 5 to 9, or interval 30 with timeout 5 to 10. All in seconds. |
| `probe.tolerated_failures` | Whole number from 0 to 9. |
| `regions` | Exactly the keys `eus` and `swc`. Each has `subnet_id` and `certificate_secret_id`. The two subnets must differ. |

Terraform does not publish DNS records. After you get separate approval, give the `edge_cname` output to the owner of the DNS zone.

## Outputs

The root module exposes these outputs ([`infra/outputs.tf`](../infra/outputs.tf), [`infra/edge.tf`](../infra/edge.tf)). Gateway and alias values come from the Sweden Central gateway unless the name says otherwise.

| Output | Content |
|---|---|
| `gateway_hostname` | Default HTTPS hostname of the Sweden Central gateway. |
| `gateway_id` | Resource ID of the Sweden Central gateway. |
| `regional_gateways` | For each region: gateway ID, hostname, and alias IDs. |
| `alias_ids` | Alias resource IDs by alias key. |
| `alias_names` | Client-facing alias names by alias key. |
| `foundry_account_ids` | Foundry account IDs by region key. |
| `foundry_deployment_ids` | Deployment IDs by `<region>/<deployment_name>`. |
| `stable_keys` | Region, deployment, and alias keys used in resource addresses. |
| `resource_group_id` | ID of the created or supplied resource group. |
| `shared_resources` | Plan-time facts about the shared layer. No secrets. |
| `module_addresses` | Gateway and access module keys. |
| `edge_resources_planned` | `7` when `ha_edge` is active, otherwise `0`. |
| `edge_cname` | DNS record value for the public hostname. It is null when `ha_edge` is not set. |

## Related

- [`monitoring.md`](monitoring.md)
- [Deployment guide](../README.md)
