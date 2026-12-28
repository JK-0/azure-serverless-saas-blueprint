output "resource_group" {
  description = "Resource group that holds everything."
  value       = azurerm_resource_group.this.name
}

output "app_urls" {
  description = "Address of each app before you connect a domain. Internal apps answer only inside the environment."
  value       = { for name, app in azurerm_container_app.this : name => "https://${app.ingress[0].fqdn}" }
}

output "dns_records" {
  description = "Records to create, without a proxy in front, before setting connect_domains."
  # A CNAME isn't allowed at the root of a domain. The A record works everywhere.
  value = {
    for name, app in var.apps : app.domain => {
      A   = { name = app.domain, value = azurerm_container_app_environment.this.static_ip_address }
      TXT = { name = "asuid.${app.domain}", value = nonsensitive(azurerm_container_app.this[name].custom_domain_verification_id) }
    } if app.domain != null
  }
}

output "github_settings" {
  description = "Values for the deploy and guard workflows. Store them as GitHub secrets."
  value = var.github == null ? null : {
    AZURE_CLIENT_ID       = azurerm_user_assigned_identity.deploy[0].client_id
    AZURE_TENANT_ID       = data.azurerm_client_config.current.tenant_id
    AZURE_SUBSCRIPTION_ID = data.azurerm_client_config.current.subscription_id
  }
}

output "free_hours_per_month" {
  description = "Hours a month every app can run at full scale, together, before Azure starts charging for CPU."
  value       = floor(local.free_vcpu_seconds / sum([for app in var.apps : app.cpu * app.max_replicas]) / 3600)
}
