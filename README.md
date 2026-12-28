# Azure serverless SaaS blueprint

[![CI](https://github.com/JK-0/azure-serverless-saas-blueprint/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/JK-0/azure-serverless-saas-blueprint/actions/workflows/ci.yml)
[![Terraform 1.10+](https://img.shields.io/badge/Terraform-1.10%2B-844FBA?logo=terraform&logoColor=white)](versions.tf)
[![azurerm provider 5.x](https://img.shields.io/badge/azurerm_provider-5.x-0078D4)](versions.tf)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue)](LICENSE)

[Architecture](docs/architecture.md) · [Operations](docs/operations.md) · [Examples](examples/)

Terraform for running a small SaaS product on Azure Container Apps, sized to stay inside the monthly free allowance. Apps scale to zero when idle, GitHub deploys without a stored Azure password, and a guard stops the apps before the free allowance runs out.

```mermaid
flowchart LR
    U["Users"] -- HTTPS --> W
    U -- HTTPS --> A
    subgraph AZ["Azure resource group"]
        subgraph ENV["Container Apps environment"]
            W["web app<br/>0 to 1 replica"]
            A["api app<br/>0 to 1 replica"]
            J["Scheduled job"]
        end
        L["Log Analytics<br/>daily cap"]
        B["Budget"]
    end
    G["GitHub Actions"] -- "deploy (OIDC)" --> ENV
    G -- "guard, every 6 hours" --> ENV
    ENV --> L
    ENV --> X["External services<br/>Postgres, storage, email, AI models"]
    B -- email --> O["You"]
```

I designed this architecture for a real project, where it runs in production, deployed by a pipeline script. This repository is a generalised Terraform version: all names, domains and addresses are examples. Its tests use a simulated Azure, so review `terraform plan` before your first apply.

## What you get

| Area | Resources |
|---|---|
| **Apps** | Any number of container apps with HTTPS, public or internal, scaling to zero |
| **Jobs** | Scheduled containers, with optional read-only access to usage and logs |
| **Deploys** | A GitHub identity through OIDC, limited to one branch and one resource group |
| **Cost control** | A free-allowance guard, a budget that warns by email, a daily cap on logs, a limit on replicas |
| **Domains** | Custom domains with free certificates that renew automatically |
| **Monitoring** | Central logs, and optional alerts for server errors and restarts |

It creates **no database**. Bring your own PostgreSQL, for example from a provider with a free serverless plan, and pass its URL as a secret.

## Is it right for your project?

**It fits** products with light or uneven traffic, run by one person or a small team:

- **AI apps and agents**: a web app plus an API or MCP server, with calls that stream for a while.
- **Early SaaS products and MVPs** that shouldn't cost anything until people use them.
- **Internal tools and dashboards** used during working hours.
- **Portfolio and demo projects** that need a real domain and HTTPS.

It suits anything that runs in a container: Django, FastAPI, Rails, Node.js, Go and others.

**Choose something else** when you need:

| Need | Better fit |
|---|---|
| An instant first response after idle time | `min_replicas = 1`, which is billed around the clock |
| Steady traffic all day | A dedicated plan or a server may cost less |
| A site that must never be stopped to save money | Leave the guard out and rely on the budget emails |
| Private networking to databases | A Container Apps environment inside your own virtual network |
| Many services with complex networking | AKS |

## Quick start

You need Terraform 1.10 or later, the Azure CLI, and a subscription where you are Owner.

```bash
az login
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)

cp examples/minimal.tfvars terraform.tfvars   # then set project and alert_email
terraform init
terraform plan
terraform apply
```

Open the address from `terraform output app_urls`. A placeholder page answers until you deploy your own image. The first request after idle time takes longer, because the app has to start.

Then follow [Operations](docs/operations.md) to set up deploys, the guard and your domain. [`examples/complete.tfvars`](examples/complete.tfvars) shows two apps, a job, domains and keyless deploys.

`terraform destroy` removes everything.

## Cost

Azure gives each subscription a monthly allowance for Container Apps: 180,000 vCPU-seconds, 360,000 GiB-seconds and 2 million requests. **All apps in the subscription share it, and it isn't a hard limit: usage beyond it is billed.**

An app uses the allowance only while a replica is running. With the default size of 0.25 vCPU and 0.5 GiB, in East US at list prices:

| Usage | Approximate cost per month |
|---|---|
| Up to 200 running hours, all apps together | $0 |
| One app running around the clock | $14 |
| Two apps running around the clock | $34 |

`terraform output free_hours_per_month` shows the figure for your own sizes. Bots and uptime checks also wake an app and use the allowance.

Other things that can cost money: logs beyond 5 GB a month (the default daily cap stays below this), metric alerts if you enable them, and the external services you connect. Check the [Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/) for your region.

### The guard

An Azure budget only sends email, and free usage never appears in billing data, so neither can keep you inside the allowance. [`scripts/free_tier_guard.py`](scripts/free_tier_guard.py) measures running time directly. At 80% of any allowance it stops the apps, and it starts them again the next month. **While stopped, your site is offline.** [How it works](docs/architecture.md#the-free-allowance-guard)

## Layout

```
├── main.tf            Resource group, logs, Container Apps environment
├── apps.tf            Apps and custom domains
├── jobs.tf            Scheduled jobs and their read-only roles
├── cicd.tf            GitHub deploy identity
├── monitoring.tf      Budget and optional alerts
├── examples/          Variable files and GitHub workflows
├── scripts/           Deploy, certificate and guard scripts
└── tests/             Terraform, guard and deploy script tests
```

Every setting is described in [variables.tf](variables.tf).

## Tests

```bash
terraform init && terraform test
python3 tests/test_guard.py
tests/test_deploy.sh
```

They need no Azure account and create nothing.

## License

[MIT](LICENSE)
