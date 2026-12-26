# ADR-0001: Use Terraform, with wrapped community modules and S3 state, for the AWS foundation
Date: 2026-12-25

## Context
The platform has run on a local kind cluster so far. Moving it to AWS needs a network (VPC, subnets, NAT), an EKS
cluster with nodes, IAM, and later ECR and Karpenter. These must be reproducible (create and destroy the same
environment on demand to control cost), reviewed by PR like everything else (ADR-0002), and safe: no secrets in Git,
encrypted state, and nothing open to the internet by default. In-cluster resources are already handled by Argo CD;
this decision is about what has to exist *before* there is a cluster to run Argo CD in.

## Decision
- **Terraform** (1.17, AWS provider `~> 6.75`) in its own repo, `paved-road-infra` (ADR-0002).
- **Wrap the community modules** in thin platform modules: `modules/network` wraps `terraform-aws-modules/vpc`
  6.9.0, and `modules/eks` wraps `terraform-aws-modules/eks` 21.31.0. Versions are pinned exactly. The wrappers bake
  in the platform's defaults, so an environment only passes a name, a CIDR and sizes:
  - private nodes only
  - one NAT gateway in dev (configurable)
  - subnet tags for load balancers
  - EKS access entries instead of `aws-auth`
  - control-plane audit logs
  - IMDSv2 required with hop limit 1, so pods can't borrow the node's role
  - the Pod Identity agent
  - a public API endpoint only for listed CIDRs (`0.0.0.0/0` rejected by validation)
- **Environments are folders** (`envs/dev`, later `envs/prod`) calling the same modules with different values. No
  Terraform workspaces: a folder per environment makes the target explicit in every command and PR.
- **Remote state in S3** created by a small `bootstrap` stack: versioning, SSE-KMS with a customer-managed key
  (rotation on), public access blocked, ACLs off, TLS-only bucket policy, old versions kept for 90 days.
  **S3-native locking** (`use_lockfile`), so no DynamoDB table. Account-specific values go in a git-ignored
  `backend.hcl`.
- **CI on every PR, with no AWS credentials yet:** `terraform fmt`, `validate`, `tflint` (with the AWS ruleset) and
  `trivy config` as a gate on HIGH/CRITICAL findings. Accepted risks live in `.trivyignore.yaml`, each with a reason
  and an **expiry date**.
- Region **eu-north-1** (Stockholm). Kubernetes **1.37** (newest in EKS standard support).

## Consequences
- **Good:**
  - The whole AWS environment is code: it can be reviewed, recreated and destroyed, so dev only costs money while it
    runs (about $0.25/hour, so `apply` at the start of a session and `destroy` at the end).
