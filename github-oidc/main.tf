# GitHub OIDC: lets GitHub Actions log in to AWS with short-lived credentials (no stored keys).
# Applied ONCE from a laptop with SSO admin (CI can't create the role it needs to log in).
# State lives in the shared state bucket: terraform init -backend-config=../envs/dev/backend.hcl

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  backend "s3" {
    key          = "github-oidc/terraform.tfstate"
    region       = "eu-north-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project   = "paved-road"
      ManagedBy = "terraform"
      Stack     = "github-oidc"
      Repo      = "codeddamian/paved-road-infra"
    }
  }
}

variable "region" {
  description = "AWS region (same as the platform)."
  type        = string
  default     = "eu-north-1"
}

data "aws_caller_identity" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  state_bucket = "paved-road-tfstate-${local.account_id}"
}

data "aws_kms_alias" "state" {
  name = "alias/paved-road-tfstate"
}

# 1. Trust GitHub as an identity provider. AWS checks GitHub's signature on every token.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"] # the token's "aud": it was minted for AWS STS
}

# 2. Who may assume the plan role: only this repo, only on pull requests.
data "aws_iam_policy_document" "plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals" # exact match, no wildcards: other repos and branches are refused
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${var.github_sub_prefix}:pull_request"]
    }
  }
}

resource "aws_iam_role" "plan" {
  name                 = "paved-road-tf-plan"
  description          = "Read-only role for terraform plan on pull requests (GitHub OIDC)"
  assume_role_policy   = data.aws_iam_policy_document.plan_trust.json
  max_session_duration = 3600 # 1 hour
}

# 3. What the plan role may do: read everything (to refresh state and compare)...
resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

# ...plus the ONE write a plan needs: the state lock file (and the KMS key that encrypts state).
data "aws_iam_policy_document" "plan_state" {
  statement {
    sid       = "StateLockFile"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:aws:s3:::${local.state_bucket}/envs/dev/platform.tfstate.tflock"]
  }
  statement {
    sid       = "StateEncryption"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
    resources = [data.aws_kms_alias.state.target_key_arn]
  }
}

resource "aws_iam_role_policy" "plan_state" {
  name   = "terraform-state-lock"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan_state.json
}

output "plan_role_arn" {
  description = "Set as the GitHub repo variable AWS_PLAN_ROLE_ARN."
  value       = aws_iam_role.plan.arn
}

# GitHub puts permanent IDs in the token's "sub" (immutable subject):
# repo:<owner>@<owner_id>/<repo>@<repo_id>. Matching the IDs (not just the names) means a
# deleted-and-recreated repo with the same name can never use this role.
# Check it with: gh api repos/codeddamian/paved-road-infra/actions/oidc/customization/sub
variable "github_sub_prefix" {
  description = "The token's sub prefix for this repo (immutable owner and repo IDs)."
  type        = string
  default     = "repo:codeddamian@84016219/paved-road-infra@1513085799"
}
