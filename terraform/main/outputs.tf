output "raw_bucket" {
  value = aws_s3_bucket.raw.bucket
}

output "pipeline_user" {
  value = aws_iam_user.pipeline.name
}
