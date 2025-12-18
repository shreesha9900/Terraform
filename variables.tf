variable "subscription_id" {
  type        = string
  description = "Azure Subscription ID"
}

variable "client_id" {
  type        = string
  description = "Azure Client ID (App ID)"
}

variable "client_secret" {
  type        = string
  sensitive   = true
  description = "Azure Client Secret"
}

variable "tenant_id" {
  type        = string
  description = "Azure Tenant ID"
}

variable "trusted_source_ip" {
  type        = string
  description = "Trusted IP or CIDR allowed for RDP access (e.g., 203.0.113.1/32)"
}
