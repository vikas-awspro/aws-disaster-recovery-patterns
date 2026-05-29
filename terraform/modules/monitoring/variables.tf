variable "primary_region"   { type = string }
variable "secondary_region" { type = string }

variable "email_subscribers"  { type = list(string)  default = [] }
variable "pagerduty_endpoint" { type = string  default = ""  sensitive = true }

variable "tags" {
  type    = map(string)
  default = {}
}
