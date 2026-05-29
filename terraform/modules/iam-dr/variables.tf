variable "alerts_sns_arn" { type = string }

variable "ic_trusted_principals" {
  description = "ARNs allowed to assume the DR Incident Commander role (with MFA)"
  type        = list(string)
}

variable "tags" {
  type    = map(string)
  default = {}
}
