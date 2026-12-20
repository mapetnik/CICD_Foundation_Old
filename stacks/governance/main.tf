terraform {
  required_version = ">= 1.9.0"
  backend "azurerm" {
    key              = "governance/tenant.tfstate"
    container_name   = "governance-state"
    use_azuread_auth = true
  }
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

# Privileged operator root. Never register it as a routine workload domain.
variable "tenant_id" {
  description = "Explicit Microsoft Entra tenant ID for the authorized governance session."
  type        = string
  default     = null
}

variable "subscription_id" {
  description = "Explicit Azure provider subscription in the selected tenant; not an association target."
  type        = string
  default     = null
}

variable "config_path" {
  description = "Optional absolute path to the privately validated governance YAML template."
  type        = string
  default     = null
}

variable "authorize_governance" {
  description = "Explicit privileged operator authorization, supplied outside tracked templates."
  type        = bool
  default     = false
}

variable "authorize_subscription_associations" {
  description = "Separately authorize subscription placement changes."
  type        = bool
  default     = false
}

variable "authorize_remediation" {
  description = "Separately authorize policy remediation after managed identity RBAC verification."
  type        = bool
  default     = false
}

locals {
  configuration = yamldecode(file(coalesce(var.config_path, "${path.module}/../../scopes/tenant/governance/governance.yaml"))).governance
}

provider "azurerm" {
  features {}
  tenant_id                       = var.tenant_id
  subscription_id                 = var.subscription_id
  resource_provider_registrations = "none"
}

module "governance" {
  source = "../../modules/platform/tenant-governance"

  configuration                       = local.configuration
  tenant_id                           = var.tenant_id
  subscription_id                     = var.subscription_id
  authorize_governance                = var.authorize_governance
  authorize_subscription_associations = var.authorize_subscription_associations
  authorize_remediation               = var.authorize_remediation
}

output "management_group_ids" {
  description = "Management group IDs indexed by stable configuration key."
  value       = module.governance.management_group_ids
}

output "policy_assignment_ids" {
  description = "Policy assignment IDs indexed by stable configuration key."
  value       = module.governance.policy_assignment_ids
}

output "policy_identity_principal_ids" {
  description = "Managed identity principal IDs for separately authorized remediation RBAC."
  value       = module.governance.policy_identity_principal_ids
}
