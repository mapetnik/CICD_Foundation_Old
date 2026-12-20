output "management_group_ids" {
  description = "Managed and referenced management groups by stable key."
  value       = local.management_group_ids
}

output "policy_assignment_ids" {
  description = "Policy assignment resource IDs by stable key."
  value       = { for key, assignment in local.policy_assignments : key => assignment.id }
}

output "policy_identity_principal_ids" {
  description = "System-assigned identity principal IDs for separately approved remediation RBAC."
  value = {
    for key, assignment in local.policy_assignments : key => assignment.identity[0].principal_id
    if try(local.assignments[key].managed_identity, false)
  }
}
