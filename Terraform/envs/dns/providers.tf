terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# Route 53 is a global service whose API is served from us-east-1.
provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = {
      Project     = var.project
      Environment = "global"
      Owner       = var.owner
    }
  }
}
