terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  # Remote state in the bootstrap bucket. Account-specific values (bucket, KMS key) live in
  # backend.hcl, which is NOT committed: terraform init -backend-config=backend.hcl
  backend "s3" {
    key          = "envs/dev/platform.tfstate"
    region       = "eu-north-1"
    encrypt      = true
    use_lockfile = true # S3-native locking (Terraform >= 1.10): no DynamoDB table needed
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project     = "paved-road"
      Environment = "dev"
      ManagedBy   = "terraform"
      Repo        = "codeddamian/paved-road-infra"
    }
  }
}
