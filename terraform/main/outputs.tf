output "raw_bucket" {
  value = aws_s3_bucket.raw.bucket
}

output "pipeline_user" {
  value = aws_iam_user.pipeline.name
}

output "snowflake_stage" {
  value = snowflake_stage_external_s3.raw_lake.fully_qualified_name
}
