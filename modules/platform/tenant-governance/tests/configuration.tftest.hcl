mock_provider "azurerm" {}

variables {
  tenant_id            = "00000000-0000-0000-0000-000000000001"
  subscription_id      = "00000000-0000-0000-0000-000000000002"
  authorize_governance = true
  configuration = {
    enabled = true
    management_groups = {
      enabled   = true
      id_prefix = "fixture"
      groups = {
        organization = { enabled = true, existing = false, display_name = "Organization", level = 1, parent = "root" }
        platform     = { enabled = true, existing = false, display_name = "Platform", level = 2, parent = "organization" }
        corp         = { enabled = true, existing = false, display_name = "Corporate", level = 3, parent = "platform" }
        confidential = { enabled = true, existing = false, display_name = "Confidential", level = 4, parent = "corp" }
        workload     = { enabled = true, existing = false, display_name = "Workload", level = 5, parent = "confidential" }
        isolated     = { enabled = true, existing = false, id = "explicit-isolated", display_name = "Isolated", level = 6, parent = "workload" }
      }
    }
    policies = {
      enabled = true
      catalog = {
        locations = { enabled = true, definition_id = "/providers/Microsoft.Authorization/policyDefinitions/e56962a6-4747-49cd-b67b-bf8b01975c4c" }
      }
      assignments = {
        locations = {
          enabled          = true
          target           = "corp"
          policy           = "locations"
          display_name     = "Allowed locations"
          description      = "Evaluate regional placement."
          enforce          = false
          managed_identity = false
          parameters       = { listOfAllowedLocations = { value = ["westeurope"] } }
        }
      }
    }
  }
}

run "authorized_hierarchy" {
  command = plan

  assert {
    condition     = length(azurerm_management_group.level_1) == 1 && length(azurerm_management_group.level_2) == 1 && length(azurerm_management_group.level_3) == 1 && length(azurerm_management_group.level_4) == 1 && length(azurerm_management_group.level_5) == 1 && length(azurerm_management_group.level_6) == 1
    error_message = "All six hierarchy levels must be resolved."
  }

  assert {
    condition     = azurerm_management_group.level_1["organization"].name == "fixture" && azurerm_management_group.level_4["confidential"].name == "fixture-confidential" && azurerm_management_group.level_6["isolated"].name == "explicit-isolated"
    error_message = "Group names must resolve from the prefix or explicit ID without changing instance keys."
  }

  assert {
    condition     = length(azurerm_management_group_policy_assignment.this) == 1 && !azurerm_management_group_policy_assignment.this["locations"].enforce
    error_message = "The policy assignment must be scoped to the selected group without enforcement."
  }

  assert {
    condition     = length(azurerm_management_group_subscription_association.this) == 0 && length(azurerm_management_group_policy_remediation.this) == 0
    error_message = "Associations and remediation must remain opt-in."
  }
}

run "deny_missing_authorization" {
  command = plan

  variables {
    authorize_governance = false
  }

  expect_failures = [terraform_data.authorization[0]]
}
