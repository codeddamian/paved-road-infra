variable "region" {
  description = "AWS region. eu-north-1 (Stockholm)."
  type        = string
  default     = "eu-north-1"
}

variable "admin_cidrs" {
  description = "Your public IP as a /32, Set in terraform.tfvars"
  type        = list(string)
  default     = []
}
