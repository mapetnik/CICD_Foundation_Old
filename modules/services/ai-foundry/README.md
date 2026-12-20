# ai-foundry

Deploys a secure, private-only Azure AI platform:

- Azure OpenAI (`azurerm_cognitive_account`, `kind = "OpenAI"`)
- Azure AI Search (`azurerm_search_service`)

Both have `public_network_access_enabled = false` and are reachable only
through private endpoints placed into an existing subnet (typically the
hub's shared-services subnet, rather than a dedicated spoke VNet, since
these are PaaS resources with no VM/compute footprint of their own).
Private DNS zones can be supplied from central networking. If absent, the
module creates and links a service-specific private DNS zone.

For additional enforcement, explicitly configure the separately authorized
tenant-governance module with suitable Azure Policy definitions and assignments.
No policy is automatically created by this AI service module.

## Configuration

The services root resolves enabled AI instances from
`scopes/<scope>/services/ai-services/`. It selects the service kind, SKU,
region, private endpoint subnet, central DNS, model deployments and optional
RBAC/diagnostics from the resolved configuration. Network and platform
dependencies are resolved by the root.

See [variables.tf](./variables.tf) for the module contract and
[services root](../../../stacks/services/main.tf) for the actual module call.
Keep optional service instances disabled until their configuration and regional
availability have been verified.

## Outputs

| Name                  | Description                                             |
| ----------------------- | ----------------------------------------------------------- |
| openai_account_id     | Resource ID of the Azure OpenAI account                 |
| openai_endpoint       | Endpoint URL (reachable only from the private network)  |
| search_service_id     | Resource ID of the Azure AI Search service               |
| search_service_name   | Name of the Azure AI Search service                       |
