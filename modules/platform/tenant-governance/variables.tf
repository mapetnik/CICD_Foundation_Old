variable "configuration" {
  description = "Governance configuration: hierarchy, catalog, definitions, initiatives, assignments, exemptions and remediations."
  type        = any
  default     = { enabled = false }
}

variable "tenant_id" {
  description = "Explicit tenant ID; used to resolve the existing tenant root group."
  type        = string
  default     = null
}

variable "subscription_id" {
  description = "Explicit provider subscription ID in the selected tenant."
  type        = string
  default     = null
}

variable "authorize_governance" {
  description = "Explicit authorization for privileged management-plane operations."
  type        = bool
  default     = false
}

variable "authorize_subscription_associations" {
  description = "Separate approval for subscription association operations."
  type        = bool
  default     = false
}

variable "authorize_remediation" {
  description = "Separate approval for remediation execution."
  type        = bool
  default     = false
}
