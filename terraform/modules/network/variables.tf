variable "name"     { type = string }
variable "region"   { type = string }
variable "vpc_cidr" { type = string  default = "10.50.0.0/16" }

variable "tags" {
  type    = map(string)
  default = {}
}
