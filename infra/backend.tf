terraform {
  backend "s3" {
    key          = "rag-docs/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}
