terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = { source = "hashicorp/aws", version = ">= 5.40" }
  }

  backend "s3" {
    bucket         = "dr-patterns-tfstate"
    key            = "secondary/terraform.tfstate"
    region         = "ap-south-1"
    dynamodb_table = "dr-patterns-tfstate-lock"
    encrypt        = true
    kms_key_id     = "alias/dr-patterns-tfstate"
  }
}

provider "aws" {
  region = var.secondary_region
  default_tags {
    tags = {
      Project    = "aws-disaster-recovery-patterns"
      Role       = "secondary"
      ManagedBy  = "terraform"
    }
  }
}

# Read primary's outputs — needed for the IC role ARN and the SNS topic.
data "terraform_remote_state" "primary" {
  backend = "s3"
  config = {
    bucket = "dr-patterns-tfstate"
    key    = "primary/terraform.tfstate"
    region = "ap-south-1"
  }
}
