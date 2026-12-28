locals {
  tags = {
    project    = var.project
    managed-by = "terraform"
  }

  # First-apply images. The deploy pipeline replaces them. The app image answers
  # on $PORT, so ingress is healthy whatever port you choose.
  placeholder_app_image = "us-docker.pkg.dev/google-samples/containers/gke/hello-app:1.0"
  placeholder_job_image = "mcr.microsoft.com/k8se/quickstart-jobs:latest"

  # Container Apps secret names allow only lowercase letters, digits and hyphens.
  secret_names = {
    for name in distinct(flatten([
      [for app in var.apps : tolist(app.secrets)],
      [for job in var.jobs : tolist(job.secrets)],
    ])) : name => lower(replace(name, "_", "-"))
  }

  # Monthly Container Apps allowance, per subscription.
  free_vcpu_seconds = 180000
}

resource "azurerm_resource_group" "this" {
  name     = "${var.project}-rg"
  location = var.location
  tags     = local.tags
}

resource "azurerm_log_analytics_workspace" "this" {
  name                = "${var.project}-logs"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_days
  daily_quota_gb      = var.log_daily_quota_gb
  tags                = local.tags
}

resource "azurerm_container_app_environment" "this" {
  name                       = "${var.project}-env"
  resource_group_name        = azurerm_resource_group.this.name
  location                   = azurerm_resource_group.this.location
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id
  tags                       = local.tags

  # Pay per use only. Dedicated profiles have a fixed hourly fee.
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}
