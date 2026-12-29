# Claude on Azure AI Gateway

Terraform connects a dedicated Azure AI Gateway to existing Claude deployments.  
Clients use the alias name and authenticate with Microsoft Entra ID.

This project uses Sweden Central and East US because Microsoft Foundry supports Anthropic Claude models in both regions.  
Before deployment, confirm that [your model version and deployment type are available](https://learn.microsoft.com/azure/foundry/foundry-models/concepts/models-from-partners#region-availability-by-deployment-type) in both regions.

Start with [one gateway](#1-first-deployment-single) in Sweden Central.  
It can route model requests to both Foundry regions, but it cannot survive a gateway outage.  
To add a second entry point and automatic DNS routing, [upgrade the same deployment to HA](#2-upgrade-to-high-availability-ha).

## 1. First deployment: single

![Clients connect to one Sweden Central AI Gateway. Each alias prefers Sweden Central and can fail over to East US.](docs/diagrams/single.drawio.png)

[Edit the single gateway diagram in draw.io](docs/diagrams/single.drawio)

### Prerequisites

| Prepare | What you need |
| --- | --- |
| Workstation and state | Terraform `>= 1.16, < 2.0`, Azure CLI and access to the [pinned providers](infra/versions.tf). Keep Terraform state, plans and inputs private. Use a separate state for each deployment and keep the same state for upgrades. |
| Azure subscription | Access to the dedicated Azure AI Gateway in Sweden Central. Confirm registration of `Microsoft.ApiManagement`, `Microsoft.CognitiveServices`, `Microsoft.Insights` and `Microsoft.Monitor` as applicable. Supply the full resource group ID. Use an existing group or set `create_resource_group = true` with permission to create it. |
| Microsoft Foundry | Existing accounts in Sweden Central and East US. Complete model access approval, terms and capacity allocation. For each alias, supply an existing Claude deployment name in each account and both account IDs. Prepare any projects required by your Foundry setup outside Terraform. The gateway takes account IDs, not project IDs. |
| Cross-region processing | Both modes prefer Sweden Central but can send prompts to East US, outside the EU. Obtain approval for cross-region processing before deployment. Terraform does not enforce this approval. |
| Monitoring | Existing Application Insights in the gateway subscription, linked to Log Analytics. [Enable OpenTelemetry ingestion](docs/monitoring.md) and wait for the data collection rule and all three signal endpoints. Supply the component ID, not a connection string. |
| Deployment identity | Permission to manage gateways and their children, read the Foundry deployments and monitoring resources, and assign roles on both accounts, the monitoring rule and the relevant aliases. For optional group budgets, see [directory permissions](#user-and-group-budgets). |
| Client access | Microsoft Entra users, groups or workload identities and an owner for alias access. To enforce Entra-only access, confirm that no gateway API keys exist and block key creation on every gateway. Terraform creates no keys but cannot disable key authentication by itself. |

### Configure and deploy

Run commands from the repository root. Choose the intended tenant and subscription. Copy the [single example](infra/single.tfvars.example) only for a new deployment.

```sh
az login --tenant "REPLACE-tenant-id"
az account set --subscription "REPLACE-subscription-id"
export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
cp -n infra/single.tfvars.example infra/terraform.tfvars
```

Keep `mode = "single"`.  
Replace every `REPLACE-` value in `infra/terraform.tfvars`.  
Set `foundry_role_name = "Cognitive Services User"`.  
Choose stable alias keys and a unique gateway name.  
Leave `cost_limit = null` (the default) for no budget, or set a [monthly budget](#cost-limit-example) before the first `terraform plan`.

Initialize Terraform and review the proposed changes:

```sh
terraform -chdir=infra init
terraform -chdir=infra validate
terraform -chdir=infra plan -out=single.tfplan
terraform -chdir=infra show single.tfplan
```

### Review the saved plan

Expect one AI Gateway, both regional model registrations, aliases, role assignments and a telemetry exporter. Terraform must not create, import or replace Foundry accounts, projects, deployments or monitoring destinations.

If you set `cost_limit`, also expect a `cost_limit` action on the default workspace. During the same apply, Terraform creates the gateway, reads the workspace policies and sets the budget.

Apply only the saved plan that the reviewer approved. If the plan changes, repeat the review.

### Apply the saved plan

```sh
terraform -chdir=infra apply single.tfplan
terraform -chdir=infra output -raw gateway_hostname
terraform -chdir=infra output alias_ids
```

Use the returned hostname over HTTPS. Terraform does not manage client access. Grant each authorized caller `AI Gateway Models User` at the required alias ID. The gateway's own Foundry roles do not grant client access. Confirm authorized requests work, anonymous model calls fail and telemetry arrives before onboarding clients.

## 2. Upgrade to high availability (HA)

![Traffic Manager resolves the shared hostname to a regional Application Gateway. Both AI Gateways prefer Sweden Central for inference.](docs/diagrams/ha.drawio.png)

[Edit the HA diagram in draw.io](docs/diagrams/ha.drawio)

### Additional prerequisites

Keep the original state, resource group, `gateway_name`, alias keys and Foundry inputs. Confirm a clean plan before changing anything. Do not copy a new example over your existing inputs.

Keep your existing `cost_limit` setting during the upgrade. If you set a budget, Terraform applies the same limit to the new gateway. Each gateway tracks spending separately.

| Prepare | What you need |
| --- | --- |
| Regional capacity | Access to AI Gateway in East US and `Microsoft.Network` in both regions. Allow one Standard_v2 Application Gateway with capacity 2 and one static Standard public IPv4 address per region. Terraform creates these resources. Confirm public IP allocation is permitted before rollout. |
| Subscription features | If Azure returns `SubscriptionNotRegisteredForFeature` for `Microsoft.Network/AllowBringYourOwnPublicIpAddress`, involve the subscription owner. After approval, register the named feature, wait for `Registered`, then run `az provider register -n Microsoft.Network --wait`. This is a subscription change, not a requirement to supply your own IPs. |
| Networking | An existing virtual network and dedicated Application Gateway subnet in each region. Permit inbound HTTPS on TCP 443 for clients and Traffic Manager probes, `GatewayManager` TCP 65200-65535 to `Any`, and Azure Load Balancer traffic. Allow required outbound connectivity and DNS resolution to the native gateway and Key Vault. |
| Shared identity | One existing user-assigned managed identity for both Application Gateways. Grant it `Key Vault Secrets User` on each relevant vault. The deployment identity needs permission to attach the identity, join both subnets and manage the network resources. |
| TLS | A trusted certificate for the shared hostname in Azure Key Vault, with an accessible, enabled PFX secret and exportable private key. Supply a secret URI for each listener, preferably without a version for rotation. Both can use the same URI. For private vaults, provide private connectivity and DNS from both networks. |
| Public DNS | An existing Azure DNS zone or external public zone, a shared subdomain, an owner who can publish and roll back the CNAME, and a globally unique Traffic Manager profile name. Terraform does not create the zone or publish the record. |
| Monitoring path | An HTTPS health path that reaches each local AI Gateway without invoking a model. Confirm the exact successful 2xx response on both native endpoints before enabling routing. |

### Add the East US gateway

Edit the existing `infra/terraform.tfvars`. Change `mode` to `"ha"` and add a distinct `east_us_gateway_name` as shown in the [HA example](infra/ha.tfvars.example). Leave `ha_edge` unset for now.

```sh
terraform -chdir=infra plan -out=regional.tfplan
terraform -chdir=infra show regional.tfplan
```

Review each upgrade plan before applying it. For the regional plan, expect only the new gateway, its child resources, its role assignments and the optional workspace budget. Stop if the plan replaces the original gateway or changes its grants. After approval, apply the saved plan.

```sh
terraform -chdir=infra apply regional.tfplan
terraform -chdir=infra output regional_gateways
```

Grant callers the required alias access on the second gateway. Both gateways prefer Sweden Central for model requests. At this stage, clients still select a native endpoint. Automatic gateway failover requires the routing layer below.

### Add regional HTTPS listeners and Traffic Manager

Add this object to `infra/terraform.tfvars`. Replace the placeholders, including the health path. Use the same identity for both listeners.

```hcl
ha_edge = {
  public_hostname = "REPLACE-public-hostname"
  profile_name    = "REPLACE-profile-name"
  identity_id     = "REPLACE-shared-identity-arm-id"
  ttl             = 60
  probe = {
    path               = "/REPLACE-verified-health-path"
    status_code        = 200
    interval           = 30
    timeout            = 10
    tolerated_failures = 2
  }
  regions = {
    swc = {
      subnet_id             = "REPLACE-swc-subnet-arm-id"
      certificate_secret_id = "REPLACE-swc-key-vault-secret-uri"
    }
    eus = {
      subnet_id             = "REPLACE-eus-subnet-arm-id"
      certificate_secret_id = "REPLACE-eus-key-vault-secret-uri"
    }
  }
}
```

```sh
terraform -chdir=infra plan -out=edge.tfplan
terraform -chdir=infra show edge.tfplan
```

Expect exactly seven additions: two static public IPs, two Application Gateways, one Traffic Manager Performance profile and two endpoints. After approval, apply the saved plan.

```sh
terraform -chdir=infra apply edge.tfplan
terraform -chdir=infra output edge_cname
```

### Publish the shared hostname

Before DNS cutover, confirm trusted TLS, Entra authorization, incremental streaming and healthy probes through each listener. Confirm that both Traffic Manager endpoints are online. Have the DNS owner publish the returned CNAME and TTL. Keep the previous record and native endpoints available through cache expiry. Traffic Manager selects a healthy entry region by estimated latency. It does not change the model priority or move an active stream.

To return to one gateway, move clients back to the Sweden Central hostname first. Restore or retire the CNAME and wait for DNS caches to expire. Remove `ha_edge` and `east_us_gateway_name`, then set `mode = "single"` in the same state. Review a fresh plan. Only routing resources, the East US gateway and its dependent resources and grants can be removed. Removing `ha_edge` alone keeps both gateways.

## Cost limit example

You can set a budget on the first deployment or add one later. In `infra/terraform.tfvars`, replace `cost_limit = null` with the following line to give each Entra identity US$10 per month across all aliases on a gateway. If a caller spends US$7 on `chat`, that caller has US$3 left for `fast` and all other aliases combined.

```hcl
cost_limit = { amount = 10, period = "month" }
```

Use a positive whole number of US dollars. Choose `hour`, `day`, `week`, `month` or `year`. Changing the amount preserves the policy ID.

Azure configures this limit on the gateway's [default workspace](infra/modules/gateway/cost_limit.tf). Terraform does not write policies on individual aliases. Each gateway has its own counter. Two gateways with the same US$10 budget can therefore allow up to US$10 each per identity, not US$10 combined.

If you omit `cost_limit`, Terraform sends no workspace update. Removing the input after deployment does not clear an existing Azure budget.

## User and group budgets

If you do not already have a private file, copy [cost-overrides.example.json](shared/cost-overrides.example.json) to `shared/cost-overrides.json`. Replace the example IDs with Entra object IDs from the gateway tenant. Git ignores the private file. Set the path once in `infra/terraform.tfvars` for all gateways in the deployment. The path is relative to `infra/`:

```hcl
cost_limit = {
  amount         = 10
  period         = "month"
  overrides_file = "../shared/cost-overrides.json"
}
```

The JSON file contains an ordered list. Each amount replaces the default for the same period. Use each object ID only once.

```json
[
  { "type": "user", "object_id": "11111111-1111-1111-1111-111111111111", "amount": 100 },
  { "type": "group", "object_id": "22222222-2222-2222-2222-222222222222", "amount": 50 }
]
```

The named user gets US$100 even if they belong to the group. Each other group member gets US$50, not a share of a group pool. If someone belongs to multiple listed groups, the first matching group wins. Everyone else keeps the US$10 default. A budget does not grant gateway access.

Run `terraform -chdir=infra init` to install the AzureAD provider. For group entries, Terraform reads membership, including nested groups, during planning. A service principal needs Microsoft Graph `Group.Read.All` or `Directory.Read.All` for the [group lookup](https://registry.terraform.io/providers/hashicorp/azuread/3.10.0/docs/data-sources/group). Terraform sends the same resolved list to every gateway as tenant and object ID matches. After group membership changes, plan and apply again. Protect saved plans and state because they include member IDs.

The file replaces all same-tenant identity overrides on this budget. Use `[]` to clear them. If the workspace contains other policies or unsupported selectors, Terraform stops instead of replacing them. If existing overrides are present, removing only `overrides_file` also stops the update.

## Reference

See [Architecture and validation limits](docs/ARCHITECTURE.md#validation-limits), [Configuration](docs/CONFIGURATION.md) and [Monitoring](docs/monitoring.md).

## Configure Claude Code

Run `az login` on the client. Merge this example into `~/.claude/settings.json`. The helper uses Azure CLI to get a [Microsoft Entra token](https://ai.gateway.azure.com/docs/security/authenticate-entra) without storing it in the file.

```json
{
  "apiKeyHelper": "az account get-access-token --scope https://ai.gateway.azure.com/Data.All --query accessToken -o tsv",
  "env": {
    "ANTHROPIC_BASE_URL": "https://<gateway-hostname>/default/models/anthropic",
    "ANTHROPIC_MODEL": "<sonnet-alias>",
    "ANTHROPIC_DEFAULT_SONNET_MODEL": "<sonnet-alias>",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": "<haiku-alias>",
    "ANTHROPIC_DEFAULT_OPUS_MODEL": "<opus-alias>",
    "CLAUDE_CODE_DISABLE_1M_CONTEXT": "1"
  },
  "modelOverrides": {
    "claude-haiku-5-5": "<haiku-alias>",
    "claude-sonnet-5-5": "<sonnet-alias>",
    "claude-opus-5-5": "<opus-alias>"
  }
}
```

Use the hostname from `terraform -chdir=infra output -raw gateway_hostname` or the shared HA hostname. Replace the alias placeholders with names from `terraform -chdir=infra output alias_names`, not resource IDs.

`modelOverrides` maps Claude model IDs to gateway aliases. Adjust the IDs to match your model versions, remove unused mappings and restart Claude Code.
