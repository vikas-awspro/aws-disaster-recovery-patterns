terraform {
  required_version = ">= 1.6"

  required_providers {
    aws     = { source = "hashicorp/aws",     version = ">= 5.40" }
    archive = { source = "hashicorp/archive", version = ">= 2.4"  }
  }

  backend "s3" {
    bucket         = "dr-patterns-tfstate"
    key            = "primary/terraform.tfstate"
    region         = "ap-south-1"
    dynamodb_table = "dr-patterns-tfstate-lock"
    encrypt        = true
    kms_key_id     = "alias/dr-patterns-tfstate"
  }
}

provider "aws" {
  region = var.primary_region
  default_tags {
    tags = {
      Project    = "aws-disaster-recovery-patterns"
      Role       = "primary"
      ManagedBy  = "terraform"
    }
  }
}

# The secondary-region vault (Tier 2 cross-region backup destination) and the
# Aurora Global cluster's secondary all need a second provider.
provider "aws" {
  alias  = "secondary"
  region = var.secondary_region
  default_tags {
    tags = {
      Project    = "aws-disaster-recovery-patterns"
      Role       = "secondary"
      ManagedBy  = "terraform"
    }
  }
}
