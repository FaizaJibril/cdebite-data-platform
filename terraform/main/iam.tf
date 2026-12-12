# Least-privilege identity for the pipeline (Airflow).
# It can only read/write the raw bucket — not the rest of the account.

resource "aws_iam_user" "pipeline" {
  name = "${var.project}-pipeline"
}

data "aws_iam_policy_document" "pipeline_raw_bucket" {
  statement {
    sid       = "ListRawBucket"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [aws_s3_bucket.raw.arn]
  }

  statement {
    sid       = "ReadWriteRawObjects"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.raw.arn}/*"]
  }
}

resource "aws_iam_policy" "pipeline_raw_bucket" {
  name   = "${var.project}-pipeline-raw-bucket"
  policy = data.aws_iam_policy_document.pipeline_raw_bucket.json
}

resource "aws_iam_user_policy_attachment" "pipeline_raw_bucket" {
  user       = aws_iam_user.pipeline.name
  policy_arn = aws_iam_policy.pipeline_raw_bucket.arn
}
