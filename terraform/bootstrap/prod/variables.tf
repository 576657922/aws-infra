variable "prefix" {
  type = string
}

variable "aws_profile" {
  type    = string
  default = "prod"
}

variable "account_id" {
  type = string
}

variable "github_repository" {
  type    = string
  default = "576657922/aws-infra-portfolio"
}
