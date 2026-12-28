# GitHub Actions signs in with a short-lived OIDC token, so no Azure password is
# stored. Only the exact repository and branch below are trusted.
resource "azurerm_user_assigned_identity" "deploy" {
  count = var.github == null ? 0 : 1

  name                = "${var.project}-deploy"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "github" {
  count = var.github == null ? 0 : 1

  name                      = "github"
  user_assigned_identity_id = azurerm_user_assigned_identity.deploy[0].id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = coalesce(var.github.subject, "repo:${var.github.repository}:ref:refs/heads/${var.github.branch}")
}

# This resource group only. Contributor can't grant roles to anyone.
resource "azurerm_role_assignment" "deploy" {
  count = var.github == null ? 0 : 1

  scope                = azurerm_resource_group.this.id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.deploy[0].principal_id
}
