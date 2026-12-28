variable "project" {
  description = "Short project name. Prefixes every resource and is the value of the project tag."
  type        = string
  default     = "orbit"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", var.project)) && length(var.project) <= 16
    error_message = "Use up to 16 lowercase letters, digits and single hyphens, starting with a letter."
  }
}

variable "location" {
  description = "Azure region for everything."
  type        = string
  default     = "eastus"
}

variable "apps" {
  description = <<-EOT
    Container apps, keyed by a short name such as "web" or "api".

    port         Port the container listens on. Also passed to it as PORT.
    cpu          vCPU per replica. Memory is always twice this, in GiB.
    min_replicas 0 scales to zero when idle. 1 or more is billed around the clock.
    max_replicas Upper limit, which also limits the worst-case bill.
    external     true for a public address, false to allow only apps in the environment.
    domain       Optional custom domain. Connected only when connect_domains is true.
    settings     Plain environment variables. Not for secrets.
    secrets      Names of environment variables whose values the deploy pipeline sets.
  EOT
  type = map(object({
    port         = number
    cpu          = optional(number, 0.25)
    min_replicas = optional(number, 0)
    max_replicas = optional(number, 1)
    external     = optional(bool, true)
    domain       = optional(string)
    settings     = optional(map(string), {})
    secrets      = optional(set(string), [])
  }))

  validation {
    condition     = length(var.apps) > 0 && alltrue([for name in keys(var.apps) : can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", name)) && length(name) <= 15])
    error_message = "Define at least one app. Names use up to 15 lowercase letters, digits and single hyphens."
  }

  validation {
    condition     = alltrue([for app in var.apps : app.cpu >= 0.25 && app.cpu <= 4 && floor(app.cpu * 4) == app.cpu * 4])
    error_message = "cpu must be a multiple of 0.25, from 0.25 to 4."
  }

  validation {
    condition     = alltrue([for app in var.apps : app.min_replicas >= 0 && app.max_replicas >= 1 && app.min_replicas <= app.max_replicas])
    error_message = "max_replicas must be at least 1, and min_replicas between 0 and max_replicas."
  }

  validation {
    condition     = alltrue([for app in var.apps : app.domain == null || app.external])
    error_message = "Only an external app can have a domain."
  }

  validation {
    condition     = alltrue([for app in var.apps : length(setintersection(keys(app.settings), app.secrets)) == 0 && !contains(keys(app.settings), "PORT")])
    error_message = "A name can't be in both settings and secrets, and PORT is set for you."
  }

  validation {
    condition     = alltrue(flatten([for app in var.apps : [for name in app.secrets : can(regex("^[A-Z][A-Z0-9]*(_[A-Z0-9]+)*$", name))]]))
    error_message = "Write secret names like environment variables, such as DATABASE_URL."
  }
}

variable "jobs" {
  description = <<-EOT
    Scheduled jobs, keyed by a short name.

    cron       Five-field cron expression, in UTC.
    timeout    Seconds before a run is stopped.
    retries    Extra attempts after a failure.
    read_usage true lets the job read this project's metrics and logs, for usage reports.
    Other fields work as they do for apps.
  EOT
  type = map(object({
    cron       = string
    cpu        = optional(number, 0.25)
    timeout    = optional(number, 600)
    retries    = optional(number, 1)
    read_usage = optional(bool, false)
    settings   = optional(map(string), {})
    secrets    = optional(set(string), [])
  }))
  default = {}

  validation {
    condition     = alltrue([for name in keys(var.jobs) : can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", name)) && length(name) <= 15 && !contains(keys(var.apps), name)])
    error_message = "Job names use up to 15 lowercase letters, digits and single hyphens, and can't repeat an app's name."
  }

  validation {
    condition     = alltrue([for job in var.jobs : length(split(" ", job.cron)) == 5])
    error_message = "cron needs five fields, such as \"0 6 * * *\"."
  }

  validation {
    condition     = alltrue([for job in var.jobs : job.cpu >= 0.25 && job.cpu <= 4 && floor(job.cpu * 4) == job.cpu * 4])
    error_message = "cpu must be a multiple of 0.25, from 0.25 to 4."
  }

  validation {
    condition     = alltrue([for job in var.jobs : length(setintersection(keys(job.settings), job.secrets)) == 0])
    error_message = "A name can't be in both settings and secrets."
  }

  validation {
    condition     = alltrue(flatten([for job in var.jobs : [for name in job.secrets : can(regex("^[A-Z][A-Z0-9]*(_[A-Z0-9]+)*$", name))]]))
    error_message = "Write secret names like environment variables, such as DATABASE_URL."
  }
}

variable "connect_domains" {
  description = "Attach the custom domains. Azure checks DNS, so create the records from the dns_records output first."
  type        = bool
  default     = false
}

variable "github" {
  description = <<-EOT
    Repository allowed to deploy without a stored password. null creates no deploy identity.

    subject Overrides the OIDC subject. Needed when GitHub puts numeric IDs in it: see docs/operations.md.
  EOT
  type = object({
    repository = string
    branch     = optional(string, "main")
    subject    = optional(string)
  })
  default = null

  validation {
    condition     = var.github == null || can(regex("^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$", var.github.repository))
    error_message = "Write the repository as owner/name."
  }

  validation {
    condition     = try(var.github.subject, null) == null || !can(regex("[*]", var.github.subject))
    error_message = "The subject must match exactly. Wildcards don't work."
  }
}

variable "alert_email" {
  description = "Receives budget warnings and, if enabled, metric alerts."
  type        = string

  validation {
    condition     = can(regex("^[^@ ]+@[^@ ]+\\.[^@ ]+$", var.alert_email))
    error_message = "Enter an email address."
  }
}

variable "monthly_budget" {
  description = "Budget for the resource group, in the billing currency. It sends warnings and doesn't stop anything."
  type        = number
  default     = 5

  validation {
    condition     = var.monthly_budget >= 1
    error_message = "The budget must be at least 1."
  }
}

variable "metric_alerts_enabled" {
  description = "Email when an app returns server errors or keeps restarting. Azure may charge a little for each alert rule."
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "Days to keep logs. Azure includes the first 30."
  type        = number
  default     = 30

  validation {
    condition     = var.log_retention_days >= 30 && var.log_retention_days <= 730
    error_message = "Use 30 to 730 days."
  }
}

variable "log_daily_quota_gb" {
  description = "Stop collecting logs for the day after this many GB. The default keeps a month under 5 GB."
  type        = number
  default     = 0.15

  validation {
    condition     = var.log_daily_quota_gb > 0
    error_message = "The quota must be above 0."
  }
}
