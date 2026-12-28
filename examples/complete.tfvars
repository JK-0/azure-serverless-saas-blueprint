# Two public apps and a daily report from one image, with keyless deploys.
project     = "orbit"
location    = "eastus"
alert_email = "ops@example.com"

apps = {
  web = {
    port   = 8000
    domain = "example.com"
    settings = {
      RUN_MODE        = "web"
      SITE_URL        = "https://example.com"
      WEB_CONCURRENCY = "1" # One worker process fits in 0.5 GiB.
    }
    secrets = ["SECRET_KEY", "DATABASE_URL", "LLM_API_KEY"]
  }

  api = {
    port   = 8080
    domain = "api.example.com"
    settings = {
      RUN_MODE = "api"
    }
    secrets = ["SECRET_KEY", "DATABASE_URL"]
  }
}

jobs = {
  daily-report = {
    cron       = "0 6 * * *"
    read_usage = true
    settings = {
      RUN_MODE  = "report"
      REPORT_TO = "ops@example.com"
    }
    secrets = ["SECRET_KEY", "DATABASE_URL"]
  }
}

github = {
  repository = "your-org/your-app"
  branch     = "main"
}

connect_domains       = false # Set to true after creating the DNS records.
monthly_budget        = 5
metric_alerts_enabled = true
