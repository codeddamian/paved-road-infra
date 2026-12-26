# Bootstrap: the S3 bucket that stores Terraform state for every other stack.
# it uses the local state (bootstrap/terraform.tfstate, and that never gets committed).

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project   = "paved-road"
      ManagedBy = "terraform"
      Stack     = "bootstrap"
      Owner     = "Damian Odoh"
    }
  }
}

variable "region" {
  description = "AWS region for the state bucket (same as the platform)."
  type        = string
  default     = "eu-north-1"
}

data "aws_caller_identity" "current" {}

locals {
  # Making the bucket name that's global unique with the account id.
  bucket_name = "paved-road-tfstate-${data.aws_caller_identity.current.account_id}"
}

# Used a customer-managed key as: state can contain secrets, and KMS logs every decrypt in CloudTrail.
resource "aws_kms_key" "state" {
  description             = "Encrypts Terraform state for paved-road"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_kms_alias" "state" {
  name          = "alias/paved-road-tfstate"
  target_key_id = aws_kms_key.state.key_id
}

resource "aws_s3_bucket" "state" {
  bucket = local.bucket_name
}

# Versioning: to ensure if the bucket is deleted it can be re-versioned
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.state.arn
    }
    bucket_key_enabled = true # fewer KMS calls = lower cost
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    object_ownership = "BucketOwnerEnforced" # ACLs off; access is decided by IAM and the bucket policy only
  }
}

# Refuse any request that isn't over TLS.
resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.state.arn, "${aws_s3_bucket.state.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

# Keep old state versions for 90 days, then clean up (versioning alone keeps them forever).
resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

output "state_bucket" {
  description = "Put this in envs/<env>/backend.hcl as bucket."
  value       = aws_s3_bucket.state.bucket
}

output "state_kms_key_arn" {
  description = "Put this in envs/<env>/backend.hcl as kms_key_id."
  value       = aws_kms_key.state.arn
}
