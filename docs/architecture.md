# Architecture

## One image, several roles

The example runs one container image in every app and job. An environment variable, `RUN_MODE`, selects the role. There is one build to test and store, and every part always runs the same version. Nothing depends on this: each app and job can have its own image.

## Who owns what

Terraform and the deploy pipeline both change the apps, so each setting has one owner:

| Setting | Owner |
|---|---|
| Size, scaling, ports, domains, plain settings, roles | Terraform |
| Image, secret values, registry login | Deploy pipeline |
| `free-tier-guard-stopped` tag, stopped or running state | Guard |

Terraform ignores changes to the pipeline's and guard's settings, so an apply doesn't roll back a deploy.

On the first apply, each app gets a placeholder image and each secret a placeholder value. The first deploy replaces both.

> **State contains secrets.** You never put secret values in Terraform, but the Azure provider reads them back into the state file after a deploy. Keep state in private storage with restricted access, and never commit it.

## Deploy identity

GitHub Actions exchanges a short-lived token for Azure access. Azure accepts only the exact repository and branch in the federated credential, so forks and other branches can't sign in.

The identity is Contributor on this resource group only. It can't grant roles or reach other resource groups. Anyone who can push to the deploy branch can use it, so protect that branch.

## Scaling and cost

- **`min_replicas = 0`** stops billing when nobody is using the app. The first request then waits for a container to start.
- **`max_replicas = 1`** caps the worst case. It also means one replica serves all traffic, and a crash causes a short outage. Raise it once you accept the cost.
- **Memory is always twice the CPU**, because the Consumption plan accepts only that ratio.
- **The Consumption profile** has no fixed fee. Dedicated profiles do.

Store files outside the container. Its disk is lost whenever it stops.

## The free-allowance guard

Billing data can't show how much of the allowance is left: free usage costs nothing, so it reads zero until charges begin. The guard uses the `Replicas` metric instead:

```
usage = minutes with a replica running × 60 × allocated CPU or memory
```

It runs every 6 hours from GitHub Actions:

| Situation | Action |
|---|---|
| Usage is below 80% of every allowance | Nothing |
| Usage reaches 80% of any allowance | Tag each app with the month, then stop it |
| A new month starts, and an app has an older tag | Start it and remove the tag |
| An app is stopped but has no tag | Nothing, because someone stopped it by hand |
| A measurement fails | The workflow fails, so GitHub notifies you |

Its limits:

- **It isn't exact.** With two default apps, up to 6% of the allowance can be used between checks. Larger or more numerous apps use more, so lower the threshold or check more often.
- **It counts only the apps you list.** Include every app in the subscription, since they share the allowance. Jobs aren't counted.
- **It assumes one replica.** With `max_replicas` above 1, it uses the highest replica count in each minute.
- **GitHub can delay scheduled workflows**, and disables them in public repositories after 60 days without activity.

## What it doesn't cover

- **Database backups.** Use your database provider's, and test a restore.
- **Several regions.** Everything runs in one.
- **Private networking.** Apps reach external services over the internet, with TLS.
- **Several environments.** Use a separate `project` name and state file for staging. It shares the free allowance unless it has its own subscription.
