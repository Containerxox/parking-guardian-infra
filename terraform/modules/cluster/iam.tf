# ---------------------------------------------------------------------------
# Pod Identity 역할 — backend(API) 편 (architecture.md 4.6, 4.8). worker·relay 는 iam_phase2.tf, KEDA 는 iam_keda.tf 에 있고,
# 워크로드마다 서로 다른 ServiceAccount·역할을 쓴다.
#
# 동작: Pod 의 AWS SDK(boto3, aws cli) → 노드의 Pod Identity Agent → "이 Pod 의 ServiceAccount 에 연결된 역할" 의 임시 자격 증명.
#   연결(association) = (클러스터, Namespace, ServiceAccount 이름) ↔ IAM 역할. ServiceAccount 에 어노테이션이 필요 없고(IRSA 와 차이),
#   역할 신뢰 정책에 클러스터별 OIDC 공급자도 필요 없다(이 파일 위쪽의 pod_identity_trust 와 같은 신뢰 정책을 모든 Pod Identity 역할이 공유).
#
# config 리포 쪽: Namespace parking-guardian, ServiceAccount backend (계약표). 이름이 다르면 자격 증명이 안 나와
#   S3 호출이 "Unable to locate credentials" 로 실패한다.
#
# 권한 범위 (최소 권한, 삭제 없음):
#   backend    사진 버킷 violations/*·inbox/* 에 Put/Get(Head 포함), 판별 큐 SendMessage.   모델 버킷 권한 없음(API 는 모델을 읽지 않는다)
#
# 이것은 "AWS 권한" 의 분리다. 아래 한계는 그대로 남는다 (설계 4.6 / 검토 문서 aws-review.md):
#   - 노드 IAM 역할(nodes.tf: ECR 읽기, CNI, SSM)은 IMDS(홉 제한 2)를 통해 같은 노드의 모든 Pod 가 닿을 수 있다.
#   - 네트워크 수준에서는 같은 노드의 다른 Pod 도 노드 SG 로 RDS 5432 에 닿을 수 있다. 다만 DB 자격 증명(Secret)을 받지 못한다.
# ---------------------------------------------------------------------------

# Pod Identity 역할의 공용 신뢰 정책: 주체는 pods.eks.amazonaws.com, 동작은 AssumeRole + TagSession(둘 다 필요).
# 이 스택의 Pod Identity 역할(backend, worker, relay, KEDA, EBS CSI)이 모두 이 정책을 쓴다.
data "aws_iam_policy_document" "pod_identity_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "backend" {
  # 사진 저장·조회. HeadObject 는 GetObject 권한으로 허용된다(별도 action 없음).
  statement {
    sid    = "PhotosReadWrite"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
    ]
    resources = ["${var.photos_bucket_arn}/violations/*"]
  }

  # Phase 2 (iam_phase2.tf 머리말 참고): 접수가 inbox/ 에 생성 전용으로 쓰고, 중복 요청 때 다시 읽는다.
  statement {
    sid       = "InboxWriteRead"
    effect    = "Allow"
    actions   = ["s3:PutObject", "s3:GetObject"]
    resources = ["${var.photos_bucket_arn}/inbox/*"]
  }

  statement {
    sid       = "PhotosListForNotFound"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [var.photos_bucket_arn]
  }

  statement {
    sid       = "JudgementQueueSend"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [var.judgement_queue_arn]
  }
}

resource "aws_iam_role" "backend" {
  name               = "${var.name_prefix}-backend"
  description        = "Pod Identity role for backend (SA ${local.app_namespace}/${local.backend_service_account}): photos put/get only"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json # addons.tf 의 공용 신뢰 정책

  tags = {
    Name = "${var.name_prefix}-backend"
  }
}

resource "aws_iam_role_policy" "backend_s3" {
  name   = "s3-photos"
  role   = aws_iam_role.backend.name
  policy = data.aws_iam_policy_document.backend.json
}

# < 연결 > Namespace·ServiceAccount 는 아직 클러스터에 없어도 된다(이름만 등록). config 리포가 뒤에 만들면 그때부터 동작.
resource "aws_eks_pod_identity_association" "backend" {
  cluster_name    = aws_eks_cluster.this.name
  namespace       = local.app_namespace
  service_account = local.backend_service_account
  role_arn        = aws_iam_role.backend.arn

  tags = {
    Name = "${var.name_prefix}-backend"
  }

  depends_on = [aws_eks_addon.pod_identity_agent]
}
