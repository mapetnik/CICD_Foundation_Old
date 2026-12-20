mock_provider "azurerm" {}

run "disabled_template" {
  command = plan

  assert {
    condition     = length(output.management_group_ids) == 0 && length(output.policy_assignment_ids) == 0 && length(output.policy_identity_principal_ids) == 0
    error_message = "The tracked template must not create any Azure governance objects."
  }
}
