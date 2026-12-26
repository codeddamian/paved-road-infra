variable "name" {
  description = "Cluster name."
  type        = string
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version. 1.37 = newest in standard support (until 2027-12)."
  type        = string
  default     = "1.37"
}

variable "vpc_id" {
  description = "VPC from the network module."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnets from the network module (2+ AZs)."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "EKS needs subnets in at least 2 availability zones."
  }
}

variable "public_access_cidrs" {
  description = "CIDRs allowed to reach the Kubernetes API from the internet (e.g. [\"203.0.113.7/32\"]). Empty = private endpoint only."
  type        = list(string)
  default     = []

  validation {
    condition     = !contains(var.public_access_cidrs, "0.0.0.0/0")
    error_message = "Don't open the Kubernetes API to the whole internet; list specific CIDRs."
  }
}

variable "system_instance_types" {
  description = "Instance types for the system node group."
  type        = list(string)
  default     = ["t3.medium"]
}

variable "system_node_count" {
  description = "Number of system nodes."
  type        = number
  default     = 2
}

variable "tags" {
  description = "Extra tags for every resource."
  type        = map(string)
  default     = {}
}
