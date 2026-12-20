locals {
  enabled = try(var.configuration.enabled, false)
  groups = {
    for key, group in try(var.configuration.management_groups.groups, {}) : key => group
    if local.enabled && try(var.configuration.management_groups.enabled, false) && try(group.enabled, false)
  }
  id_prefix = try(var.configuration.management_groups.id_prefix, "")
  group_names = {
    for key, group in local.groups : key => coalesce(try(group.id, null), local.id_prefix == "" ? key : (group.level == 1 ? local.id_prefix : "${local.id_prefix}-${key}"))
  }
  associations = {
    for key, association in try(var.configuration.management_groups.subscription_associations.assignments, {}) : key => association
    if local.enabled && try(var.configuration.management_groups.subscription_associations.enabled, false) && try(association.enabled, false)
  }
  tenant_root_id = var.tenant_id == null ? null : "/providers/Microsoft.Management/managementGroups/${var.tenant_id}"
  existing_groups = {
    for key, group in local.groups : key => group if try(group.existing, false)
  }
  managed_groups = {
    for key, group in local.groups : key => group if !try(group.existing, false)
  }
  catalog = {
    for key, policy in try(var.configuration.policies.catalog, {}) : key => policy.definition_id
    if local.enabled && try(var.configuration.policies.enabled, false) && try(policy.enabled, false)
  }
  definitions = {
    for key, definition in try(var.configuration.policies.definitions, {}) : key => definition
    if local.enabled && try(var.configuration.policies.enabled, false) && try(definition.enabled, false)
  }
  initiatives = {
    for key, initiative in try(var.configuration.policies.initiatives, {}) : key => initiative
    if local.enabled && try(var.configuration.policies.enabled, false) && try(initiative.enabled, false)
  }
  assignments = {
    for key, assignment in try(var.configuration.policies.assignments, {}) : key => assignment
    if local.enabled && try(var.configuration.policies.enabled, false) && try(assignment.enabled, false)
  }
  exemptions = {
    for key, exemption in try(var.configuration.policies.exemptions, {}) : key => exemption
    if local.enabled && try(var.configuration.policies.enabled, false) && try(exemption.enabled, false)
  }
  remediations = {
    for key, remediation in try(var.configuration.policies.remediations, {}) : key => remediation
    if local.enabled && try(var.configuration.policies.enabled, false) && try(remediation.enabled, false)
  }
  target_ids = {
    for key, target in try(var.configuration.policies.targets, {}) : key => target.id
    if local.enabled && try(var.configuration.policies.enabled, false) && try(target.enabled, false)
  }
  uuid = "^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$"
}

# Native Terraform preconditions fail closed even when the module is called
# directly, independently of the offline template validator.
resource "terraform_data" "authorization" {
  count = local.enabled ? 1 : 0

  lifecycle {
    precondition {
      condition     = !local.enabled || (var.authorize_governance && can(regex(local.uuid, var.tenant_id)) && can(regex(local.uuid, var.subscription_id)))
      error_message = "Enabled governance requires explicit privileged authorization and tenant/subscription IDs."
    }
    precondition {
      condition = (
        (try(var.configuration.management_groups.enabled, false) || !anytrue([for group in values(try(var.configuration.management_groups.groups, {})) : try(group.enabled, false)])) &&
        (try(var.configuration.management_groups.subscription_associations.enabled, false) || !anytrue([for association in values(try(var.configuration.management_groups.subscription_associations.assignments, {})) : try(association.enabled, false)])) &&
        (try(var.configuration.policies.enabled, false) || !anytrue(flatten([
          for section in ["catalog", "definitions", "initiatives", "targets", "assignments", "exemptions", "remediations"] :
          [for item in values(try(var.configuration.policies[section], {})) : try(item.enabled, false)]
        ])))
      )
      error_message = "Enabled governance objects require their parent feature switches."
    }
    precondition {
      condition     = length(local.associations) == 0 || var.authorize_subscription_associations
      error_message = "Subscription associations require separate authorization."
    }
    precondition {
      condition     = length(local.remediations) == 0 || var.authorize_remediation
      error_message = "Remediation requires separate authorization."
    }
    precondition {
      condition = alltrue([
        for key, group in local.groups :
        can(regex("^[a-z0-9][a-z0-9-]{0,89}$", key)) && key != "root" &&
        can(regex("^[a-z0-9][a-z0-9-]{0,89}$", local.group_names[key])) && local.group_names[key] != lower(coalesce(var.tenant_id, "missing")) &&
        try(group.level >= 1 && group.level <= 6 && floor(group.level) == group.level, false) &&
        try(group.level == 1 ? group.parent == "root" : local.groups[group.parent].level == group.level - 1, false)
      ]) && length(distinct(values(local.group_names))) == length(local.groups) && (local.id_prefix == "" || can(regex("^[a-z0-9][a-z0-9-]{0,89}$", local.id_prefix)))
      error_message = "Management groups require unique stable IDs and an acyclic hierarchy of up to six levels; level one uses root."
    }
    precondition {
      condition = alltrue([
        for key, association in local.associations :
        can(regex(local.uuid, association.subscription_id)) && contains(keys(local.groups), association.management_group)
      ]) && length(distinct([for association in values(local.associations) : lower(association.subscription_id)])) == length(local.associations)
      error_message = "Subscription associations require unique subscription IDs and an enabled management group."
    }
    precondition {
      condition = alltrue([
        for key, target in local.target_ids :
        !contains(keys(local.groups), key) && can(regex("^/subscriptions/[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}(/resourceGroups/[A-Za-z0-9_.()-]+)?$", target))
      ])
      error_message = "Policy targets must be explicit subscription or resource group IDs and may not shadow group keys."
    }
    precondition {
      condition = length(distinct(concat(keys(local.catalog), keys(local.definitions), keys(local.initiatives)))) == length(local.catalog) + length(local.definitions) + length(local.initiatives) && alltrue([
        for id in values(local.catalog) : can(regex("(?i)^/providers/Microsoft.Authorization/policy(Set)?Definitions/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", id))
      ])
      error_message = "Policy references require unique keys and valid public built-in definition or initiative IDs."
    }
    precondition {
      condition = alltrue([
        for key, assignment in local.assignments :
        can(regex("^[a-z0-9][a-z0-9-]{0,23}$", key)) &&
        !startswith(key, "cicd-state-") &&
        contains(concat(keys(local.groups), keys(local.target_ids)), assignment.target) &&
        contains(concat(keys(local.catalog), keys(local.definitions), keys(local.initiatives)), assignment.policy) &&
        (!try(assignment.managed_identity, false) || try(length(assignment.location) > 0, false))
      ])
      error_message = "Policy assignments require a unique short name, enabled target, policy reference and identity location when applicable."
    }
    precondition {
      condition = alltrue([
        for item in values(local.exemptions) :
        contains(keys(local.assignments), item.assignment) && contains(["Waiver", "Mitigated"], item.category) &&
        contains(concat(keys(local.groups), keys(local.target_ids)), try(item.target, local.assignments[item.assignment].target)) &&
        try(length(trimspace(item.description)) > 0 && timecmp(item.expires_on, plantimestamp()) > 0, false)
      ])
      error_message = "Exemptions require a managed assignment, category, justification and expiration."
    }
    precondition {
      condition = alltrue([
        for item in values(local.remediations) :
        try(local.assignments[item.assignment].managed_identity && item.rbac_verified == true, false)
      ])
      error_message = "Remediation requires a managed assignment identity and explicitly verified RBAC."
    }
  }
}

data "azurerm_management_group" "existing" {
  for_each = local.existing_groups
  name     = local.group_names[each.key]

  lifecycle {
    postcondition {
      condition     = lower(self.parent_management_group_id) == lower(each.value.level == 1 ? local.tenant_root_id : "/providers/Microsoft.Management/managementGroups/${local.group_names[each.value.parent]}")
      error_message = "Existing management group parent does not match the declared hierarchy."
    }
  }
}

# Only distinct levels are used to express a native Terraform dependency graph.
# Existing parents can be referenced without importing or modifying them.

resource "azurerm_management_group" "level_1" {
  for_each                   = { for key, group in local.managed_groups : key => group if group.level == 1 }
  name                       = local.group_names[each.key]
  display_name               = each.value.display_name
  parent_management_group_id = local.tenant_root_id
  depends_on                 = [terraform_data.authorization]

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_management_group" "level_2" {
  for_each                   = { for key, group in local.managed_groups : key => group if group.level == 2 }
  name                       = local.group_names[each.key]
  display_name               = each.value.display_name
  parent_management_group_id = try(data.azurerm_management_group.existing[each.value.parent].id, azurerm_management_group.level_1[each.value.parent].id)
  depends_on                 = [terraform_data.authorization]

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_management_group" "level_3" {
  for_each                   = { for key, group in local.managed_groups : key => group if group.level == 3 }
  name                       = local.group_names[each.key]
  display_name               = each.value.display_name
  parent_management_group_id = try(data.azurerm_management_group.existing[each.value.parent].id, azurerm_management_group.level_2[each.value.parent].id)
  depends_on                 = [terraform_data.authorization]

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_management_group" "level_4" {
  for_each                   = { for key, group in local.managed_groups : key => group if group.level == 4 }
  name                       = local.group_names[each.key]
  display_name               = each.value.display_name
  parent_management_group_id = try(data.azurerm_management_group.existing[each.value.parent].id, azurerm_management_group.level_3[each.value.parent].id)
  depends_on                 = [terraform_data.authorization]

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_management_group" "level_5" {
  for_each                   = { for key, group in local.managed_groups : key => group if group.level == 5 }
  name                       = local.group_names[each.key]
  display_name               = each.value.display_name
  parent_management_group_id = try(data.azurerm_management_group.existing[each.value.parent].id, azurerm_management_group.level_4[each.value.parent].id)
  depends_on                 = [terraform_data.authorization]

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_management_group" "level_6" {
  for_each                   = { for key, group in local.managed_groups : key => group if group.level == 6 }
  name                       = local.group_names[each.key]
  display_name               = each.value.display_name
  parent_management_group_id = try(data.azurerm_management_group.existing[each.value.parent].id, azurerm_management_group.level_5[each.value.parent].id)
  depends_on                 = [terraform_data.authorization]

  lifecycle {
    prevent_destroy = true
  }
}

locals {
  management_group_ids = merge(
    { for key, group in data.azurerm_management_group.existing : key => group.id },
    { for key, group in azurerm_management_group.level_1 : key => group.id },
    { for key, group in azurerm_management_group.level_2 : key => group.id },
    { for key, group in azurerm_management_group.level_3 : key => group.id },
    { for key, group in azurerm_management_group.level_4 : key => group.id },
    { for key, group in azurerm_management_group.level_5 : key => group.id },
    { for key, group in azurerm_management_group.level_6 : key => group.id },
  )
  targets = merge(local.management_group_ids, local.target_ids)
}

resource "azurerm_management_group_subscription_association" "this" {
  for_each            = local.associations
  management_group_id = local.management_group_ids[each.value.management_group]
  subscription_id     = "/subscriptions/${each.value.subscription_id}"
  depends_on          = [terraform_data.authorization]

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_policy_definition" "custom" {
  for_each            = local.definitions
  name                = each.key
  display_name        = each.value.display_name
  description         = each.value.description
  policy_type         = "Custom"
  mode                = try(each.value.mode, "All")
  management_group_id = local.management_group_ids[each.value.management_group]
  policy_rule         = jsonencode(each.value.rule)
  parameters          = try(jsonencode(each.value.parameters), null)
  metadata            = try(jsonencode(each.value.metadata), null)
  depends_on          = [terraform_data.authorization]

  lifecycle {
    prevent_destroy = true
  }
}

locals {
  policy_definition_ids = merge(local.catalog, { for key, definition in azurerm_policy_definition.custom : key => definition.id })
}

resource "azurerm_management_group_policy_set_definition" "custom" {
  for_each            = local.initiatives
  name                = each.key
  display_name        = each.value.display_name
  description         = each.value.description
  policy_type         = "Custom"
  management_group_id = local.management_group_ids[each.value.management_group]
  parameters          = try(jsonencode(each.value.parameters), null)
  metadata            = try(jsonencode(each.value.metadata), null)

  dynamic "policy_definition_reference" {
    for_each = each.value.policies
    content {
      policy_definition_id = local.policy_definition_ids[policy_definition_reference.value.policy]
      reference_id         = policy_definition_reference.key
      parameter_values     = try(jsonencode(policy_definition_reference.value.parameters), null)
    }
  }

  depends_on = [terraform_data.authorization]

  lifecycle {
    prevent_destroy = true
  }
}

locals {
  policy_ids = merge(local.policy_definition_ids, { for key, initiative in azurerm_management_group_policy_set_definition.custom : key => initiative.id })
  assignment_targets = {
    for key, assignment in local.assignments : key => contains(keys(local.groups), assignment.target) ? "management_group" : (
      strcontains(lower(lookup(local.target_ids, assignment.target, "")), "/resourcegroups/") ? "resource_group" : "subscription"
    )
  }
}

resource "azurerm_management_group_policy_assignment" "this" {
  for_each             = { for key, assignment in local.assignments : key => assignment if local.assignment_targets[key] == "management_group" }
  name                 = each.key
  display_name         = each.value.display_name
  description          = each.value.description
  management_group_id  = local.targets[each.value.target]
  policy_definition_id = local.policy_ids[each.value.policy]
  enforce              = try(each.value.enforce, false)
  parameters           = try(jsonencode(each.value.parameters), null)
  location             = try(each.value.managed_identity, false) ? each.value.location : null

  dynamic "identity" {
    for_each = try(each.value.managed_identity, false) ? [1] : []
    content {
      type = "SystemAssigned"
    }
  }

  depends_on = [terraform_data.authorization, azurerm_management_group_subscription_association.this]

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_subscription_policy_assignment" "this" {
  for_each             = { for key, assignment in local.assignments : key => assignment if local.assignment_targets[key] == "subscription" }
  name                 = each.key
  display_name         = each.value.display_name
  description          = each.value.description
  subscription_id      = local.targets[each.value.target]
  policy_definition_id = local.policy_ids[each.value.policy]
  enforce              = try(each.value.enforce, false)
  parameters           = try(jsonencode(each.value.parameters), null)
  location             = try(each.value.managed_identity, false) ? each.value.location : null

  dynamic "identity" {
    for_each = try(each.value.managed_identity, false) ? [1] : []
    content {
      type = "SystemAssigned"
    }
  }

  depends_on = [terraform_data.authorization, azurerm_management_group_subscription_association.this]

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_resource_group_policy_assignment" "this" {
  for_each             = { for key, assignment in local.assignments : key => assignment if local.assignment_targets[key] == "resource_group" }
  name                 = each.key
  display_name         = each.value.display_name
  description          = each.value.description
  resource_group_id    = local.targets[each.value.target]
  policy_definition_id = local.policy_ids[each.value.policy]
  enforce              = try(each.value.enforce, false)
  parameters           = try(jsonencode(each.value.parameters), null)
  location             = try(each.value.managed_identity, false) ? each.value.location : null

  dynamic "identity" {
    for_each = try(each.value.managed_identity, false) ? [1] : []
    content {
      type = "SystemAssigned"
    }
  }

  depends_on = [terraform_data.authorization, azurerm_management_group_subscription_association.this]

  lifecycle {
    prevent_destroy = true
  }
}

locals {
  policy_assignments = merge(
    azurerm_management_group_policy_assignment.this,
    azurerm_subscription_policy_assignment.this,
    azurerm_resource_group_policy_assignment.this,
  )
}

# Exemptions may target the assignment scope or a declared descendant.
# Azure validates ancestry; assignment scope validation is never disabled.
locals {
  exemption_targets = {
    for key, exemption in local.exemptions : key => try(exemption.target, local.assignments[exemption.assignment].target)
  }
  exemption_scopes = {
    for key, target in local.exemption_targets : key => contains(keys(local.groups), target) ? "management_group" : (
      strcontains(lower(lookup(local.target_ids, target, "")), "/resourcegroups/") ? "resource_group" : "subscription"
    )
  }
}

resource "azurerm_management_group_policy_exemption" "this" {
  for_each                        = { for key, exemption in local.exemptions : key => exemption if local.exemption_scopes[key] == "management_group" }
  name                            = each.key
  management_group_id             = local.targets[local.exemption_targets[each.key]]
  policy_assignment_id            = local.policy_assignments[each.value.assignment].id
  exemption_category              = each.value.category
  description                     = each.value.description
  expires_on                      = each.value.expires_on
  policy_definition_reference_ids = try(each.value.policy_definition_reference_ids, null)
  depends_on                      = [terraform_data.authorization]
}

resource "azurerm_management_group_policy_remediation" "this" {
  for_each                       = { for key, remediation in local.remediations : key => remediation if local.assignment_targets[remediation.assignment] == "management_group" }
  name                           = each.key
  management_group_id            = local.targets[local.assignments[each.value.assignment].target]
  policy_assignment_id           = local.policy_assignments[each.value.assignment].id
  policy_definition_reference_id = try(each.value.policy_definition_reference_id, null)
  depends_on                     = [terraform_data.authorization]
}

resource "azurerm_subscription_policy_exemption" "this" {
  for_each                        = { for key, exemption in local.exemptions : key => exemption if local.exemption_scopes[key] == "subscription" }
  name                            = each.key
  subscription_id                 = local.targets[local.exemption_targets[each.key]]
  policy_assignment_id            = local.policy_assignments[each.value.assignment].id
  exemption_category              = each.value.category
  description                     = each.value.description
  expires_on                      = each.value.expires_on
  policy_definition_reference_ids = try(each.value.policy_definition_reference_ids, null)
  depends_on                      = [terraform_data.authorization]
}

resource "azurerm_subscription_policy_remediation" "this" {
  for_each                       = { for key, remediation in local.remediations : key => remediation if local.assignment_targets[remediation.assignment] == "subscription" }
  name                           = each.key
  subscription_id                = local.targets[local.assignments[each.value.assignment].target]
  policy_assignment_id           = local.policy_assignments[each.value.assignment].id
  policy_definition_reference_id = try(each.value.policy_definition_reference_id, null)
  depends_on                     = [terraform_data.authorization]
}

resource "azurerm_resource_group_policy_exemption" "this" {
  for_each                        = { for key, exemption in local.exemptions : key => exemption if local.exemption_scopes[key] == "resource_group" }
  name                            = each.key
  resource_group_id               = local.targets[local.exemption_targets[each.key]]
  policy_assignment_id            = local.policy_assignments[each.value.assignment].id
  exemption_category              = each.value.category
  description                     = each.value.description
  expires_on                      = each.value.expires_on
  policy_definition_reference_ids = try(each.value.policy_definition_reference_ids, null)
  depends_on                      = [terraform_data.authorization]
}

resource "azurerm_resource_group_policy_remediation" "this" {
  for_each                       = { for key, remediation in local.remediations : key => remediation if local.assignment_targets[remediation.assignment] == "resource_group" }
  name                           = each.key
  resource_group_id              = local.targets[local.assignments[each.value.assignment].target]
  policy_assignment_id           = local.policy_assignments[each.value.assignment].id
  policy_definition_reference_id = try(each.value.policy_definition_reference_id, null)
  depends_on                     = [terraform_data.authorization]
}
