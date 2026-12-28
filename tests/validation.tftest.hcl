# Unsafe or impossible input is rejected. Needs no Azure account.
mock_provider "azurerm" {}

variables {
  alert_email = "ops@example.com"
  apps        = { web = { port = 8000 } }
}

run "rejects_unusual_cpu" {
  command = plan

  variables {
    apps = { web = { port = 8000, cpu = 0.3 } }
  }

  expect_failures = [var.apps]
}

run "rejects_min_above_max" {
  command = plan

  variables {
    apps = { web = { port = 8000, min_replicas = 2 } }
  }

  expect_failures = [var.apps]
}

run "rejects_domain_on_an_internal_app" {
  command = plan

  variables {
    apps = { web = { port = 8000, external = false, domain = "example.com" } }
  }

  expect_failures = [var.apps]
}

run "rejects_secret_repeated_as_a_plain_setting" {
  command = plan

  variables {
    apps = { web = { port = 8000, settings = { API_KEY = "x" }, secrets = ["API_KEY"] } }
  }

  expect_failures = [var.apps]
}

run "rejects_invalid_secret_names" {
  command = plan

  variables {
    apps = { web = { port = 8000, secrets = ["api-key"] } }
  }

  expect_failures = [var.apps]
}

run "rejects_job_named_like_an_app" {
  command = plan

  variables {
    jobs = { web = { cron = "0 6 * * *" } }
  }

  expect_failures = [var.jobs]
}

run "rejects_incomplete_cron" {
  command = plan

  variables {
    jobs = { report = { cron = "0 6 * *" } }
  }

  expect_failures = [var.jobs]
}

run "rejects_wildcard_oidc_subject" {
  command = plan

  variables {
    github = { repository = "your-org/your-app", subject = "repo:your-org/*" }
  }

  expect_failures = [var.github]
}

run "rejects_bad_project_name" {
  command = plan

  variables {
    project = "My_Project"
  }

  expect_failures = [var.project]
}
