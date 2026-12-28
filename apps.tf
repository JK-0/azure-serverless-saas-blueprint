resource "azurerm_container_app" "this" {
  for_each = var.apps

  name                         = "${var.project}-${each.key}"
  resource_group_name          = azurerm_resource_group.this.name
  container_app_environment_id = azurerm_container_app_environment.this.id
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = local.tags

  template {
    min_replicas = each.value.min_replicas
    max_replicas = each.value.max_replicas

    container {
      name   = each.key
      image  = local.placeholder_app_image
      cpu    = each.value.cpu
      memory = "${each.value.cpu * 2}Gi"

      dynamic "env" {
        for_each = merge(each.value.settings, { PORT = tostring(each.value.port) })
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

  ingress {
    external_enabled           = each.value.external
    target_port                = each.value.port
    allow_insecure_connections = false

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  lifecycle {
    ignore_changes = [
      # Owned by the deploy pipeline.
      template[0].container[0].image,
      secret,
      registry,
      # Owned by the free tier guard.
      tags["free-tier-guard-stopped"],
    ]
  }
}

# Adds the hostname only. scripts/bind-domain.sh then requests the free
# certificate and binds it, which Terraform must leave alone.
resource "azurerm_container_app_custom_domain" "this" {
  for_each = { for name, app in var.apps : name => app.domain if var.connect_domains && app.domain != null }

  name             = each.value
  container_app_id = azurerm_container_app.this[each.key].id

  lifecycle {
    ignore_changes = [certificate_binding_type, container_app_environment_certificate_id]
  }
}
