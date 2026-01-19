terraform {
  required_version = ">= 1.0"

  backend "s3" {
    bucket         = "" #Change this to your bucket name
    key            = "eks/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "" #Change this to your DynamoDB table name
    encrypt        = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.20"
    }
    helm = {
      source  = "hashicorp/helm"
      version = ">= 2.9"
    }
    tls = {
      source  = "hashicorp/tls"
      version = ">= 4.0"
    }
  }
}
