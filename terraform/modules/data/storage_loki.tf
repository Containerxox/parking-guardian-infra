# ---------------------------------------------------------------------------
# Loki(로그 저장소) 청크·인덱스 버킷 (R4, 계획 R4_PLAN §15-1)
#
# 환경마다 하나(pg-dev-loki-<계정>, pg-prod-loki-<계정>). 사진 버킷·ALB 로그 버킷과 섞지 않는다(접근 주체와 만료 규칙이 다르다).
# 보안: 퍼블릭 접근 차단 4종, SSE-S3, 소유권 BucketOwnerEnforced, TLS 전용 정책, 버전 관리 끔, force_destroy=false.
#   버전 관리를 켜면 Loki 가 지워도(보존 만료) 이전 버전이 남아 비용이 줄지 않는다. 그래서 끈다(기본값 = 리소스를 만들지 않음).
#
# Lifecycle: 삭제 주체는 Loki compactor(보존 기간)이고, S3 Lifecycle 은 그 보조(비용 상한)다.
#   규칙은 청크 prefix `pg/`(테넌트 ID, 2026-12-11 dev 에서 `aws s3 ls` 로 확인)에만 건다. 버킷 전체 만료 금지:
#   `index/`(인덱스·삭제 요청 데이터)가 같이 지워진다. 보관 등급 전환(IA·Glacier)은 쓰지 않는다. 일수는 환경 변수(dev 30, prod 120).
#
# 접근 권한(IAM)은 cluster 모듈의 iam_loki.tf 가 가진다(역할 → 이 버킷 하나로 한정).
# ---------------------------------------------------------------------------
locals {
  loki_bucket = "${var.name_prefix}-loki-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket" "loki" {
  bucket = local.loki_bucket

  force_destroy = false

  tags = {
    Name = local.loki_bucket
  }
}

resource "aws_s3_bucket_ownership_controls" "loki" {
  bucket = aws_s3_bucket.loki.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "loki" {
  bucket = aws_s3_bucket.loki.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "loki" {
  bucket = aws_s3_bucket.loki.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

data "aws_iam_policy_document" "loki_bucket" {
  statement {
    sid    = "DenyInsecureTransport"
    effect = "Deny"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.loki.arn,
      "${aws_s3_bucket.loki.arn}/*",
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "loki" {
  bucket = aws_s3_bucket.loki.id
  policy = data.aws_iam_policy_document.loki_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.loki]
}

output "loki_bucket_name" {
  description = "Loki 청크·인덱스 버킷 이름. config 리포 platform/loki/values-<환경>.yaml 의 bucketNames.chunks 등(export-loki-values.py 가 채운다)."
  value       = aws_s3_bucket.loki.bucket
}

output "loki_bucket_arn" {
  description = "Loki 버킷 ARN. cluster 스택의 Loki Pod Identity 역할이 이 버킷 하나만 접근하도록 쓴다."
  value       = aws_s3_bucket.loki.arn
}

resource "aws_s3_bucket_lifecycle_configuration" "loki" {
  bucket = aws_s3_bucket.loki.id

  rule {
    id     = "expire-loki-chunks"
    status = "Enabled"

    filter {
      prefix = "pg/"
    }

    expiration {
      days = var.loki_chunk_expire_days
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}
