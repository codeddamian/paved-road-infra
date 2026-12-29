# paved-road-infra

Terraform for the AWS foundation of **Paved Road**, an internal developer platform: the network and EKS cluster
that the GitOps repo ([paved-roads](https://github.com/codeddamian/paved-roads)) then fills via Argo CD.
Why a separate repo: [ADR-0002 in paved-roads](https://github.com/codeddamian/paved-roads/blob/main/docs/adr/0002-split-repos-by-owner-and-permission.md).
Why Terraform and this layout: [ADR-0001](docs/adr/0001-terraform-for-the-aws-foundation.md).

## Layout
```
bootstrap/            S3 state bucket + KMS key (local state, run once per account)
modules/network/      wraps terraform-aws-modules/vpc 6.9.0 with platform defaults
modules/eks/          wraps terraform-aws-modules/eks 21.31.0 with platform defaults
envs/dev/             calls the modules with dev values; state in S3 (envs/dev/platform.tfstate)
github-oidc/          GitHub OIDC provider + read-only plan role for PRs (applied once from a laptop)
.github/workflows/    CI: fmt, validate, tflint, trivy config, terraform plan (dev) on PRs
```

## What the platform defaults are
| Area | Default | Why |
|---|---|---|
| Network | 2 AZs, private /20 + public /24 per AZ, 1 NAT in dev | nodes never get public IPs; pods get VPC IPs (VPC CNI), so private subnets are large |
| Kubernetes API | private endpoint; public only for listed CIDRs (`0.0.0.0/0` refused by validation) | the API is the keys to the cluster |
| Access | EKS access entries (`authentication_mode = "API"`) | the old `aws-auth` ConfigMap is easy to break and hard to audit |
| Nodes | `system` managed group, 2 × t3.medium, AL2023, IMDSv2 required, hop limit 1 | pods can't steal the node's IAM role from instance metadata |
| Pod AWS access | `eks-pod-identity-agent` add-on | pods get AWS roles without static keys |
| Logs | control-plane `api`, `audit`, `authenticator` to CloudWatch, 30 days | who did what, who logged in |
| State | S3 + SSE-KMS (rotating key), versioning, TLS-only, public access blocked, S3-native lock | state can hold secrets; two applies must never run at once |

## Checks on every PR
| Check | Catches |
|---|---|
| `terraform fmt -check` | inconsistent formatting |
| `terraform validate` (each stack, `-backend=false`) | wrong inputs, typos, type errors (it downloads the real modules) |
| `tflint` + AWS ruleset 0.50.0 | invalid instance types, unused/undocumented variables |
| `trivy config` (HIGH/CRITICAL = fail) | security misconfigurations, including inside the community modules |
| `plan (dev)` | what the PR would change in AWS, posted as a PR comment (`Plan: X to add, Y to change, Z to destroy`) |

All of them are **required** to merge into `main` (4 CI jobs: fmt + validate, tflint, trivy, plan).

Accepted risks are listed in [`.trivyignore.yaml`](.trivyignore.yaml), each with a reason and an **expiry date**.
Today: AWS-0104 (nodes can reach the internet through NAT, needed to pull images), until 2027-06-30.

### How `plan (dev)` logs in to AWS (no stored keys)
GitHub OIDC: the job gets a short-lived signed token from GitHub, and AWS swaps it for **1-hour credentials** of the role
`paved-road-tf-plan`. The role trusts only this repo's pull requests, matched by GitHub's **immutable subject**
(`repo:<owner>@<owner_id>/<repo>@<repo_id>:pull_request`), so a deleted and re-created repo with the same name can't use it.
It is **read-only** (`ReadOnlyAccess`) plus one write: the Terraform state lock file.
Because this repo is public, the admin IP is a masked secret, and only the plan's summary line is logged or commented.
Proven with the IAM policy simulator (create/delete actions denied; state file write denied, lock file allowed) and CloudTrail.

## Status
| Step | Status |
|---|---|
| Modules, dev environment, bootstrap, CI checks | Done |
| AWS account: SSO login (IAM Identity Center, temporary credentials), budget alarm, old access keys deactivated | Done |
| `bootstrap` apply (state bucket + KMS key) | Done, verified (HTTP requests denied, versioning on) |
| GitHub OIDC: read-only `plan (dev)` on every PR, required check | Done (PR #2) |
| `apply` dev from a laptop (SSO) after a reviewed plan: EKS 1.37 up, 2 nodes Ready in 2 AZs, then `destroy` | Done (2026-12-29: 56 added → verified → 56 destroyed) |
| Argo CD bootstrapped on EKS from paved-roads; AWS add-ons (Karpenter, AWS Load Balancer Controller, external-dns) | Next |
| Applies from CI behind an approval gate; private-only API reached over SSM | Designed, later |

## Using it
Applies run from a laptop with SSO, **only from an up-to-date `main`** (so what's built is exactly what was reviewed in a PR).
```bash
export AWS_PROFILE=<your-sso-admin-profile> && aws sso login
git switch main && git pull --ff-only
echo "admin_cidrs = [\"$(curl -s https://checkip.amazonaws.com)/32\"]" > envs/dev/terraform.tfvars   # gitignored
terraform -chdir=envs/dev init -backend-config=backend.hcl
terraform -chdir=envs/dev plan -out=dev.tfplan             # must match the PR comment
terraform -chdir=envs/dev apply dev.tfplan                 # ~15-20 min, ~$0.25/hour while it exists
aws eks update-kubeconfig --region eu-north-1 --name paved-road-dev --alias eks-dev
terraform -chdir=envs/dev plan -destroy -out=destroy.tfplan
terraform -chdir=envs/dev apply destroy.tfplan             # at the end of every session
```
First time in a new account: `terraform -chdir=bootstrap init && terraform -chdir=bootstrap apply`, then copy
`envs/dev/backend.hcl.example` to `backend.hcl` and fill it from `terraform -chdir=bootstrap output`.

