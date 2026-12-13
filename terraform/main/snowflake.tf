# Snowflake: warehouse, database, RAW schema, roles (RBAC), pipeline service user,
# and the S3 storage integration + external stage over the raw data lake.

provider "snowflake" {
  organization_name = var.snowflake_organization
  account_name      = var.snowflake_account
  user              = "TERRAFORM_SVC"
  role              = "ACCOUNTADMIN"
  authenticator     = "SNOWFLAKE_JWT"
  private_key       = file(var.snowflake_tf_private_key_path)
}

locals {
  sf_db             = "CDEBITE"
  sf_integration_rl = "cdebite-snowflake-s3-read"
}

# --- Compute -------------------------------------------------------------------

resource "snowflake_warehouse" "main" {
  name                = "CDEBITE_WH"
  warehouse_size      = "XSMALL"
  auto_suspend        = 60 # seconds idle before it stops billing
  auto_resume         = true
  initially_suspended = true
  comment             = "CDEBite pipeline + BI warehouse"
}

# --- Storage -------------------------------------------------------------------

resource "snowflake_database" "main" {
  name    = local.sf_db
  comment = "CDEBite unified analytics database"
}

resource "snowflake_schema" "raw" {
  database = snowflake_database.main.name
  name     = "RAW"
  comment  = "Landing tables loaded from the S3 raw layer (VARIANT records)"
}

# --- Roles (RBAC) ---------------------------------------------------------------
# LOADER      -> writes RAW            (Airflow load task)
# TRANSFORMER -> reads RAW, builds dbt (Airflow dbt task)
# ANALYST     -> reads modelled data   (BI / analysts)

resource "snowflake_account_role" "loader" {
  name = "CDEBITE_LOADER"
}

resource "snowflake_account_role" "transformer" {
  name = "CDEBITE_TRANSFORMER"
}

resource "snowflake_account_role" "analyst" {
  name = "CDEBITE_ANALYST"
}

# Custom roles roll up to SYSADMIN (Snowflake best practice).
resource "snowflake_grant_account_role" "to_sysadmin" {
  for_each         = { loader = "CDEBITE_LOADER", transformer = "CDEBITE_TRANSFORMER", analyst = "CDEBITE_ANALYST" }
  role_name        = each.value
  parent_role_name = "SYSADMIN"
  depends_on       = [snowflake_account_role.loader, snowflake_account_role.transformer, snowflake_account_role.analyst]
}

# Every role can use the warehouse and database.
resource "snowflake_grant_privileges_to_account_role" "wh_usage" {
  for_each          = toset(["CDEBITE_LOADER", "CDEBITE_TRANSFORMER", "CDEBITE_ANALYST"])
  account_role_name = each.value
  privileges        = ["USAGE"]
  on_account_object {
    object_type = "WAREHOUSE"
    object_name = snowflake_warehouse.main.name
  }
  depends_on = [snowflake_account_role.loader, snowflake_account_role.transformer, snowflake_account_role.analyst]
}

resource "snowflake_grant_privileges_to_account_role" "db_usage" {
  for_each          = toset(["CDEBITE_LOADER", "CDEBITE_ANALYST"])
  account_role_name = each.value
  privileges        = ["USAGE"]
  on_account_object {
    object_type = "DATABASE"
    object_name = snowflake_database.main.name
  }
  depends_on = [snowflake_account_role.loader, snowflake_account_role.analyst]
}

# Transformer may create the dbt schemas (staging, marts, ...).
resource "snowflake_grant_privileges_to_account_role" "transformer_db" {
  account_role_name = snowflake_account_role.transformer.name
  privileges        = ["USAGE", "CREATE SCHEMA"]
  on_account_object {
    object_type = "DATABASE"
    object_name = snowflake_database.main.name
  }
}

# Loader: create + write tables in RAW.
resource "snowflake_grant_privileges_to_account_role" "loader_raw_schema" {
  account_role_name = snowflake_account_role.loader.name
  privileges        = ["USAGE", "CREATE TABLE"]
  on_schema {
    schema_name = snowflake_schema.raw.fully_qualified_name
  }
}

# Transformer: read RAW (current and future tables).
resource "snowflake_grant_privileges_to_account_role" "transformer_raw_schema" {
  account_role_name = snowflake_account_role.transformer.name
  privileges        = ["USAGE"]
  on_schema {
    schema_name = snowflake_schema.raw.fully_qualified_name
  }
}

resource "snowflake_grant_privileges_to_account_role" "transformer_raw_future_tables" {
  account_role_name = snowflake_account_role.transformer.name
  privileges        = ["SELECT"]
  on_schema_object {
    future {
      object_type_plural = "TABLES"
      in_schema          = snowflake_schema.raw.fully_qualified_name
    }
  }
}

resource "snowflake_grant_privileges_to_account_role" "transformer_raw_all_tables" {
  account_role_name = snowflake_account_role.transformer.name
  privileges        = ["SELECT"]
  on_schema_object {
    all {
      object_type_plural = "TABLES"
      in_schema          = snowflake_schema.raw.fully_qualified_name
    }
  }
}

# Analyst: read every future schema/table/view dbt creates in the database.
resource "snowflake_grant_privileges_to_account_role" "analyst_future_schemas" {
  account_role_name = snowflake_account_role.analyst.name
  privileges        = ["USAGE"]
  on_schema {
    future_schemas_in_database = snowflake_database.main.name
  }
}

resource "snowflake_grant_privileges_to_account_role" "analyst_future_tables" {
  for_each          = toset(["TABLES", "VIEWS"])
  account_role_name = snowflake_account_role.analyst.name
  privileges        = ["SELECT"]
  on_schema_object {
    future {
      object_type_plural = each.value
      in_database        = snowflake_database.main.name
    }
  }
}

# --- Pipeline service user (key-pair auth, no password) ------------------------

resource "snowflake_service_user" "pipeline" {
  name              = "CDEBITE_PIPELINE"
  comment           = "Airflow / dbt service user"
  default_role      = snowflake_account_role.transformer.name
  default_warehouse = snowflake_warehouse.main.name
  timezone          = "UTC" # timestamps without an offset are read as UTC
  rsa_public_key    = trimspace(replace(replace(file(var.snowflake_pipeline_public_key_path), "-----BEGIN PUBLIC KEY-----", ""), "-----END PUBLIC KEY-----", ""))
}

resource "snowflake_grant_account_role" "pipeline_roles" {
  for_each   = toset(["CDEBITE_LOADER", "CDEBITE_TRANSFORMER"])
  role_name  = each.value
  user_name  = snowflake_service_user.pipeline.name
  depends_on = [snowflake_account_role.loader, snowflake_account_role.transformer]
}

# Your own login can use the project roles too (for development in Snowsight/dbt).
resource "snowflake_grant_account_role" "human_roles" {
  for_each   = toset(["CDEBITE_LOADER", "CDEBITE_TRANSFORMER", "CDEBITE_ANALYST"])
  role_name  = each.value
  user_name  = var.snowflake_human_user
  depends_on = [snowflake_account_role.loader, snowflake_account_role.transformer, snowflake_account_role.analyst]
}

# --- S3 access: storage integration + external stage ---------------------------
# Snowflake assumes an IAM role in our AWS account (no AWS keys stored in Snowflake).

resource "snowflake_storage_integration_aws" "raw_lake" {
  name                      = "CDEBITE_S3_RAW"
  enabled                   = true
  storage_provider          = "S3"
  storage_aws_role_arn      = "arn:aws:iam::${local.account_id}:role/${local.sf_integration_rl}"
  storage_aws_external_id   = var.snowflake_external_id
  storage_allowed_locations = ["s3://${aws_s3_bucket.raw.bucket}/raw/"]
  comment                   = "Read access to the CDEBite raw data lake"
}

resource "snowflake_stage_external_s3" "raw_lake" {
  database            = snowflake_database.main.name
  schema              = snowflake_schema.raw.name
  name                = "RAW_LAKE_STAGE"
  url                 = "s3://${aws_s3_bucket.raw.bucket}/raw/"
  storage_integration = snowflake_storage_integration_aws.raw_lake.name
  comment             = "External stage over the raw S3 layer"

  depends_on = [aws_iam_role_policy.snowflake_s3_read]
}

resource "snowflake_grant_privileges_to_account_role" "loader_stage" {
  account_role_name = snowflake_account_role.loader.name
  privileges        = ["USAGE"]
  on_schema_object {
    object_type = "STAGE"
    object_name = snowflake_stage_external_s3.raw_lake.fully_qualified_name
  }
}

# AWS side: role Snowflake assumes, trusted only for Snowflake's IAM user + our external ID.
data "aws_iam_policy_document" "snowflake_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = [snowflake_storage_integration_aws.raw_lake.describe_output[0].iam_user_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.snowflake_external_id]
    }
  }
}

resource "aws_iam_role" "snowflake_s3_read" {
  name               = local.sf_integration_rl
  assume_role_policy = data.aws_iam_policy_document.snowflake_trust.json
}

data "aws_iam_policy_document" "snowflake_s3_read" {
  statement {
    actions   = ["s3:GetObject", "s3:GetObjectVersion"]
    resources = ["${aws_s3_bucket.raw.arn}/raw/*"]
  }
  statement {
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [aws_s3_bucket.raw.arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["raw/*"]
    }
  }
}

resource "aws_iam_role_policy" "snowflake_s3_read" {
  name   = "read-raw-lake"
  role   = aws_iam_role.snowflake_s3_read.id
  policy = data.aws_iam_policy_document.snowflake_s3_read.json
}
