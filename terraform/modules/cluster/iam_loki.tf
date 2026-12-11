# ---------------------------------------------------------------------------
# Loki 의 Pod Identity 역할 (R4, 계획 R4_PLAN §15-1)
#
# Loki Pod(namespace monitoring, ServiceAccount loki)가 로그 청크·TSDB 인덱스를 S3 에 쓰고 읽고 보존 기간이 지난 것을 지운다.
# 권한 (최소, 버킷 하나): 버킷 s3:ListBucket·GetBucketLocation, 객체 s3:GetObject·PutObject·DeleteObject.
#   와일드카드 리소스 없음. 다른 버킷·SQS·Secrets 권한 없음. (보존 삭제는 compactor 가 DeleteObject 로 한다.)
#
# 이름 계약(contracts.tf): Namespace monitoring, ServiceAccount loki. Config 리포 platform/loki/values.yaml 의 serviceAccount.name 과 같아야 한다.
#   차트가 만드는 ServiceAccount 이름을 값으로 고정해 둔다. Namespace 는 monitoring 앱이 만든다(CreateNamespace).
# 순서: 이 연결이 Loki Pod 보다 먼저 있어야 자격 증명이 주입된다(iam_keda.tf 와 같은 이유). 없이 떴다면 StatefulSet rollout restart.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "loki" {
  statement {
    sid       = "ListLokiBucket"
    effect    = "Allow"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [var.loki_bucket_arn]
  }

  statement {
    sid       = "ReadWriteLokiObjects"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.loki_bucket_arn}/*"]
  }
}

resource "aws_iam_role" "loki" {
  name               = "${var.name_prefix}-loki"
  description        = "Pod Identity role for Loki (SA ${local.loki_namespace}/${local.loki_service_account}): read/write/delete objects in the Loki log bucket only"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json

  tags = {
    Name = "${var.name_prefix}-loki"
  }
}

resource "aws_iam_role_policy" "loki" {
  name   = "loki-log-bucket"
  role   = aws_iam_role.loki.name
  policy = data.aws_iam_policy_document.loki.json
}

resource "aws_eks_pod_identity_association" "loki" {
  cluster_name    = aws_eks_cluster.this.name
  namespace       = local.loki_namespace
  service_account = local.loki_service_account
  role_arn        = aws_iam_role.loki.arn

  tags = {
    Name = "${var.name_prefix}-loki"
  }

  depends_on = [aws_eks_addon.pod_identity_agent]
}
