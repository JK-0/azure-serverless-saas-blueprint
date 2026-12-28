# Operations

The commands use the project name `orbit`. Replace it with yours.

## Set up deploys

1. Set `github` in `terraform.tfvars` and apply.
2. Run `terraform output github_settings`, and add the three values to your application's repository as **secrets**, under **Settings → Secrets and variables → Actions**.
3. Copy [`deploy.yml`](../examples/workflows/deploy.yml) to `.github/workflows/`, and [`deploy.sh`](../scripts/deploy.sh) to `scripts/`.
4. Change the names at the top of the workflow, and list your own secrets in each deploy step.
5. For a private image, create a classic GitHub token with **only** `read:packages`, and save it as `REGISTRY_PULL_TOKEN`.
6. Push, or run **Deploy** from the Actions tab.

Your container must listen on the port in the `PORT` variable, which matches `port` in Terraform.

### If the Azure login fails

The credential's subject must match what GitHub sends exactly. Newer repositories include numeric IDs in it. Check yours:

```bash
gh api repos/OWNER/REPO/actions/oidc/customization/sub --jq .sub_claim_prefix
```

If the result contains IDs, set `subject` in `github` to that value followed by `:ref:refs/heads/main`, and apply.

## Add or change a secret

**Change a value:** update it in GitHub, then run **Deploy**.

**Add a new one:**

1. Add it to GitHub, and to the app's step in `deploy.yml`.
2. Run **Deploy**, which stores the value in Azure.
3. Add its name to `secrets` in Terraform, and apply. The app now receives it.

Keep this order. Terraform doesn't create secrets on an existing app, so the apply fails if the secret isn't there yet.

## Set up the guard

1. Copy [`free-tier-guard.yml`](../examples/workflows/free-tier-guard.yml) to `.github/workflows/`, and [`free_tier_guard.py`](../scripts/free_tier_guard.py) to `scripts/`.
2. Change the resource group and app names in the last step.
3. Run it from the Actions tab with **dry run** on. It prints the usage and changes nothing.

It uses the same three Azure secrets as the deploy, and must run from the same branch.

To bring apps back early, start each one yourself. The guard stops them again at its next check if usage is still too high.

```bash
az rest --method post --url "$(az containerapp show -n orbit-web -g orbit-rg --query id -o tsv | sed 's|^|https://management.azure.com|')/start?api-version=2024-03-01"
```

## Connect a domain

1. Set `domain` on the app and apply. Leave `connect_domains = false`.
2. Run `terraform output dns_records`, and create the records at your DNS provider. Turn off any proxy, such as Cloudflare's orange cloud, so Azure can check the domain.
3. Set `connect_domains = true` and apply.
4. Request the certificate. This can take 20 minutes:

```bash
scripts/bind-domain.sh orbit web example.com
```

The certificate is free and renews automatically while the DNS records stay in place. If you recreate the environment, its address changes and you need new records.

## Remote state

Local state is fine for a trial. For anything else, use a private storage account:

```bash
az group create -n orbit-tfstate-rg -l eastus
az storage account create -n orbittfstate -g orbit-tfstate-rg --sku Standard_LRS \
  --min-tls-version TLS1_2 --allow-blob-public-access false --allow-shared-key-access false
az role assignment create --role "Storage Blob Data Contributor" \
  --assignee "$(az ad signed-in-user show --query id -o tsv)" \
  --scope "$(az storage account show -n orbittfstate -g orbit-tfstate-rg --query id -o tsv)"
az storage container create -n tfstate --account-name orbittfstate --auth-mode login
```

The account name must be unique across Azure. A new role can take a few minutes to work. Then copy [`backend.tf.example`](../backend.tf.example) to `backend.tf`, set the names, and run `terraform init -migrate-state`. The storage costs a few cents a month.

## Everyday tasks

| Task | How |
|---|---|
| Follow an app's logs | `az containerapp logs show -n orbit-web -g orbit-rg --follow` |
| Run a job now | `az containerapp job start -n orbit-daily-report -g orbit-rg` |
| Roll back | Revert the commit and push |
| Change the size or scaling | Edit `terraform.tfvars` and apply |
| Remove everything | `terraform destroy` |

## Troubleshooting

| Problem | Likely cause |
|---|---|
| The placeholder page still shows | No deploy has succeeded yet |
| The app never becomes ready after a deploy | The container doesn't listen on `PORT` |
| The image can't be pulled | The registry token has expired or can't read packages |
| The apply fails on a custom domain | The DNS records are missing, proxied, or not visible yet |
| The apply says a secret doesn't exist | See [Add or change a secret](#add-or-change-a-secret) |
| Every app is stopped | Check for the `free-tier-guard-stopped` tag. If there is none, check that the subscription is still active: an Azure free trial disables it when it ends. |
