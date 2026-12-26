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
.github/workflows/    CI: fmt, validate, tflint, trivy config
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

## Checks on every PR (no AWS account needed)
| Check | Catches |
|---|---|
| `terraform fmt -check` | inconsistent formatting |
| `terraform validate` (each stack, `-backend=false`) | wrong inputs, typos, type errors (it downloads the real modules) |
| `tflint` + AWS ruleset 0.50.0 | invalid instance types, unused/undocumented variables |
| `trivy config` (HIGH/CRITICAL = fail) | security misconfigurations, including inside the community modules |

Accepted risks are listed in [`.trivyignore.yaml`](.trivyignore.yaml), each with a reason and an **expiry date**.
Today: AWS-0104 (nodes can reach the internet through NAT, needed to pull images), until 2027-06-30.

## Status
| Step | Status |
|---|---|
| Modules, dev environment, bootstrap, CI checks | Done (validated locally: fmt, validate, tflint, trivy all pass) |
| AWS account: SSO login (IAM Identity Center, temporary credentials), budget alarm, old access keys deactivated | Done |
| `bootstrap` apply (state bucket), `plan` dev | Next |
| GitHub OIDC → IAM roles: `plan` on PRs, `apply` from `main` | Planned |
| `apply` dev: EKS up, Argo CD bootstrapped from paved-roads | Planned |

## Using it (once an AWS account is connected)
```bash
cd bootstrap && terraform init && terraform apply           # once: state bucket + key
cd ../envs/dev && cp backend.hcl.example backend.hcl         # fill in from: terraform -chdir=../../bootstrap output
terraform init -backend-config=backend.hcl
terraform plan -var 'admin_cidrs=["<your-ip>/32"]'
terraform apply -var 'admin_cidrs=["<your-ip>/32"]'          # ~15–20 min, ~$0.25/hour while it runs
aws eks update-kubeconfig --region eu-north-1 --name paved-road-dev
terraform destroy -var 'admin_cidrs=["<your-ip>/32"]'        # at the end of every session
```
