# Free usage never appears in billing data, so any cost here means the free
# allowance has run out or something billable was added.
resource "azurerm_consumption_budget_resource_group" "this" {
  name              = "${var.project}-budget"
  resource_group_id = azurerm_resource_group.this.id
  amount            = var.monthly_budget
  time_grain        = "Monthly"

  time_period {
    start_date = formatdate("YYYY-MM-01'T'00:00:00Z", plantimestamp())
  }

  dynamic "notification" {
    for_each = [10, 50, 100]
    content {
      operator       = "GreaterThanOrEqualTo"
      threshold      = notification.value
      threshold_type = "Actual"
      contact_emails = [var.alert_email]
    }
  }

  lifecycle {
    ignore_changes = [time_period]
  }
}

resource "azurerm_monitor_action_group" "email" {
  count = var.metric_alerts_enabled ? 1 : 0

  name                = "${var.project}-email"
  resource_group_name = azurerm_resource_group.this.name
  short_name          = substr(var.project, 0, 12)
  tags                = local.tags

  email_receiver {
    name          = "alerts"
    email_address = var.alert_email
  }
}

resource "azurerm_monitor_metric_alert" "server_errors" {
  for_each = var.metric_alerts_enabled ? var.apps : {}

  name                = "${var.project}-${each.key}-5xx"
  resource_group_name = azurerm_resource_group.this.name
  scopes              = [azurerm_container_app.this[each.key].id]
  description         = "More than 5 server errors in 15 minutes."
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.App/containerApps"
    metric_name      = "Requests"
    aggregation      = "Total"
    operator         = "GreaterThan"
    threshold        = 5

    dimension {
      name     = "statusCodeCategory"
      operator = "Include"
      values   = ["5xx"]
    }
  }

  action {
    action_group_id = azurerm_monitor_action_group.email[0].id
  }
}

resource "azurerm_monitor_metric_alert" "restarts" {
  for_each = var.metric_alerts_enabled ? var.apps : {}

  name                = "${var.project}-${each.key}-restarts"
  resource_group_name = azurerm_resource_group.this.name
  scopes              = [azurerm_container_app.this[each.key].id]
  description         = "A replica has restarted more than 3 times."
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.App/containerApps"
    metric_name      = "RestartCount"
    aggregation      = "Maximum"
    operator         = "GreaterThan"
    threshold        = 3
  }

  action {
    action_group_id = azurerm_monitor_action_group.email[0].id
  }
}
