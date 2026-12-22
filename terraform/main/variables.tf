variable "region" {
  type    = string
  default = "eu-central-1"
}

variable "aws_profile" {
  type    = string
  default = "personal"
}

variable "project" {
  type    = string
  default = "cdebite"
}

# --- Snowflake ---
variable "snowflake_organization" {
  description = "Snowflake organization name (set in terraform.tfvars, git-ignored)"
  type        = string
}

variable "snowflake_account" {
  description = "Snowflake account name (set in terraform.tfvars, git-ignored)"
  type        = string
}

variable "snowflake_human_user" {
  description = "Your own Snowflake user NAME (SHOW USERS -> name), not the login email (set in terraform.tfvars, git-ignored)"
  type        = string
}

variable "snowflake_tf_private_key_path" {
  type    = string
  default = "../../credentials/snowflake/terraform_key.p8"
}

variable "snowflake_pipeline_public_key_path" {
  type    = string
  default = "../../credentials/snowflake/pipeline_key.pub"
}

variable "snowflake_external_id" {
  description = "External ID Snowflake must present when assuming the AWS role (not a secret)"
  type        = string
  default     = "cdebite-snowflake-raw-lake"
}
