# Plans the whole stack against a fake Azure: no account or credentials needed.
mock_provider "azurerm" {}

run "minimal" {
  command = plan

  variables {
    project     = "orbit"
    alert_email = "ops@example.com"
    apps        = { web = { port = 8000 } }
  }

  assert {
    condition     = azurerm_container_app.this["web"].template[0].min_replicas == 0 && azurerm_container_app.this["web"].template[0].max_replicas == 1
    error_message = "Apps must scale to zero, and to one replica at most, by default."
  }

  assert {
    condition     = azurerm_container_app.this["web"].template[0].container[0].memory == "0.5Gi"
    error_message = "Memory must be twice the CPU."
  }

  assert {
    condition     = output.free_hours_per_month == 200
    error_message = "0.25 vCPU fits 200 hours into 180,000 vCPU-seconds."
  }

  assert {
    condition     = length(azurerm_user_assigned_identity.deploy) == 0 && length(azurerm_monitor_metric_alert.server_errors) == 0
    error_message = "The deploy identity and metric alerts must be opt-in."
  }
}

run "complete" {
  command = plan

  variables {
    project     = "orbit"
    alert_email = "ops@example.com"
    apps = {
      web = {
        port     = 8000
        domain   = "example.com"
        settings = { RUN_MODE = "web" }
        secrets  = ["DATABASE_URL"]
      }
      api = { port = 8080, external = false }
    }
    jobs = {
      daily-report = { cron = "0 6 * * *", read_usage = true, secrets = ["DATABASE_URL"] }
      cleanup      = { cron = "0 3 * * 0" }
    }
    github                = { repository = "your-org/your-app" }
    metric_alerts_enabled = true
  }

  assert {
    condition = {
      for env in azurerm_container_app.this["web"].template[0].container[0].env : env.name => coalesce(env.secret_name, env.value)
    } == { RUN_MODE = "web", PORT = "8000", DATABASE_URL = "database-url" }
    error_message = "The container must get its settings, PORT and a reference to each secret."
  }

  assert {
    condition     = !azurerm_container_app.this["api"].ingress[0].external_enabled && !azurerm_container_app.this["web"].ingress[0].allow_insecure_connections
    error_message = "external = false must be private, and plain HTTP must redirect."
  }

  assert {
    condition     = length(azurerm_container_app_custom_domain.this) == 0
    error_message = "Domains must wait for connect_domains."
  }

  assert {
    condition     = keys(azurerm_role_assignment.job_metrics) == ["daily-report"] && keys(azurerm_role_assignment.job_logs) == ["daily-report"]
    error_message = "Only jobs with read_usage may read metrics and logs."
  }

  assert {
    condition     = azurerm_federated_identity_credential.github[0].subject == "repo:your-org/your-app:ref:refs/heads/main"
    error_message = "Only the given repository and branch may deploy."
  }

  assert {
    condition     = length(azurerm_monitor_metric_alert.server_errors) == 2 && length(azurerm_monitor_metric_alert.restarts) == 2
    error_message = "Each app needs both alerts."
  }
}

run "connected_domain_and_custom_subject" {
  command = plan

  variables {
    alert_email     = "ops@example.com"
    apps            = { web = { port = 8000, domain = "example.com" }, api = { port = 8080 } }
    connect_domains = true
    github          = { repository = "your-org/your-app", subject = "repo:your-org@1/your-app@2:ref:refs/heads/main" }
  }

  assert {
    condition     = keys(azurerm_container_app_custom_domain.this) == ["web"] && azurerm_container_app_custom_domain.this["web"].name == "example.com"
    error_message = "Only apps with a domain get one."
  }

  assert {
    condition     = azurerm_federated_identity_credential.github[0].subject == "repo:your-org@1/your-app@2:ref:refs/heads/main"
    error_message = "A given subject must be used as is."
  }
}
