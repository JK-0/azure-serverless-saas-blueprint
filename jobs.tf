data "azurerm_client_config" "current" {}

resource "azurerm_container_app_job" "this" {
  for_each = var.jobs

  name                         = "${var.project}-${each.key}"
  resource_group_name          = azurerm_resource_group.this.name
  location                     = azurerm_resource_group.this.location
  container_app_environment_id = azurerm_container_app_environment.this.id
  workload_profile_name        = "Consumption"
  replica_timeout_in_seconds   = each.value.timeout
  replica_retry_limit          = each.value.retries
  tags                         = local.tags

  schedule_trigger_config {
    cron_expression = each.value.cron
  }

  identity {
    type = "SystemAssigned"
  }

  template {
    container {
      name   = each.key
      image  = local.placeholder_job_image
      cpu    = each.value.cpu
      memory = "${each.value.cpu * 2}Gi"

      dynamic "env" {
        for_each = merge(each.value.settings, each.value.read_usage ? {
          AZURE_SUBSCRIPTION_ID      = data.azurerm_client_config.current.subscription_id
          AZURE_RESOURCE_GROUP       = azurerm_resource_group.this.name
          LOG_ANALYTICS_WORKSPACE_ID = azurerm_log_analytics_workspace.this.workspace_id
        } : {})
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = each.value.secrets
        content {
          name        = env.value
          secret_name = local.secret_names[env.value]
        }
      }
    }
  }

  dynamic "secret" {
    for_each = each.value.secrets
    content {
      name  = local.secret_names[secret.value]
      value = "set-by-the-deploy-pipeline"
    }
  }

  lifecycle {
    # Owned by the deploy pipeline.
    ignore_changes = [template[0].container[0].image, secret, registry]
  }
}

# Read-only access for jobs that report usage.
resource "azurerm_role_assignment" "job_metrics" {
  for_each = { for name, job in var.jobs : name => job if job.read_usage }

  scope                = azurerm_resource_group.this.id
  role_definition_name = "Monitoring Reader"
  principal_id         = azurerm_container_app_job.this[each.key].identity[0].principal_id
}

resource "azurerm_role_assignment" "job_logs" {
  for_each = { for name, job in var.jobs : name => job if job.read_usage }

  scope                = azurerm_log_analytics_workspace.this.id
  role_definition_name = "Log Analytics Reader"
  principal_id         = azurerm_container_app_job.this[each.key].identity[0].principal_id
}
