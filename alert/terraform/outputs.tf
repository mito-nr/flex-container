output "policy_id" {
  value = newrelic_alert_policy.this.id
}

output "nrql" {
  value = local.nrql
}

output "outage_workflow_automation" {
  value = {
    name    = newrelic_workflow_automation.outage_email.name
    version = newrelic_workflow_automation.outage_email.version
  }
}
