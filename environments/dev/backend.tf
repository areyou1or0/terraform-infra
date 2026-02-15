terraform {
  backend "s3" {
    bucket         = "your-terraform-state-bucket-name"
    key            = "dev/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "terraform-locks"
    encrypt        = true
  }
}
