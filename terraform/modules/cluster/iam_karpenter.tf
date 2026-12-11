# ---------------------------------------------------------------------------
# Karpenter (R2): 컨트롤러 IAM 역할(Pod Identity) + Karpenter 전용 노드 역할·인스턴스 프로파일 + EKS Access Entry + 탐색 태그
#
# Karpenter 가 하는 일: Pending Pod 를 보고 EC2 를 직접 만들어(CreateFleet) 클러스터에 붙이고, 비면 지운다. 그래서 권한이 둘로 나뉜다.
#   1) 컨트롤러 역할  Karpenter Pod(namespace karpenter, ServiceAccount karpenter)가 쓴다. EC2 를 만들고 지우는 권한. 가장 조심할 역할.
#   2) 노드 역할      Karpenter 가 만든 EC2 가 쓴다. kubelet 등록·CNI·ECR Pull·SSM. MNG 노드 역할(nodes.tf)과 같은 정책 4개이지만
#                     **역할을 따로 만든다**(결정 Q4): 두 노드 집단의 권한을 따로 줄이고 감사할 수 있다.
#
# 적용 순서(이 파일이 보장하는 것과 사람이 지킬 것):
#   [Terraform cluster 스택 apply]  노드 역할 → 인스턴스 프로파일 → Access Entry(EC2_LINUX) → 컨트롤러 역할 → Pod Identity 연결 → SG 태그
#   [그 다음 Argo CD]               karpenter 앱(차트 + CRD) → karpenter-config 앱(EC2NodeClass·NodePool)
#   Pod Identity 연결이 Karpenter Pod 보다 먼저 있어야 자격 증명이 주입된다(iam_keda.tf 와 같은 이유). 없이 떴다면 rollout restart.
#
# --- 노드가 클러스터에 합류하려면 (모두 필요, 하나라도 빠지면 EC2 는 뜨지만 Node 가 안 생긴다) -----------------------------------------
#   a) Access Entry: 노드 역할 ARN 에 type EC2_LINUX. 인증 모드가 API 라 aws-auth ConfigMap 이 아니라 Access Entry 가 노드의 kubelet 신원을
#      system:nodes 로 매핑한다. **MNG 는 EKS 가 이 항목을 자동으로 만들지만 Karpenter 노드 역할은 우리가 만들어야 한다.** (아래 aws_eks_access_entry)
#   b) 노드 역할의 정책 4개(WorkerNode, CNI, ECR PullOnly, SSM) — 인스턴스 프로파일에 담겨 EC2 에 붙는다.
#   c) 서브넷·보안 그룹: EC2NodeClass 가 태그 karpenter.sh/discovery=<클러스터 이름> 으로 찾는다. 서브넷에는 이미 있고(network 모듈),
#      **보안 그룹 2개(node SG, EKS 클러스터 SG)는 이 스택과 network 스택에서 태그를 단다.** 클러스터 SG 가 빠지면 노드가 컨트롤 플레인과 통신하지 못한다.
#   d) 컨트롤러 → 노드 역할 iam:PassRole (아래 정책).
#
# 컨트롤러 정책은 공식 CloudFormation 템플릿(karpenter-provider-aws, getting-started)을 기준으로 하되, 이 프로젝트에 맞게 줄였다:
#   - **제외**: Interruption 정책(SQS 큐·EventBridge 규칙). Spot 이 없고 interruption queue 를 만들지 않기로 했다(결정 Q5).
#     대가: EC2 예정 퇴역·상태 변경 이벤트를 Karpenter 가 미리 알지 못한다. 노드가 사라지면 Pod 는 다시 Pending → 새 노드로 복구된다.
#   - **제외**: iam:CreateInstanceProfile 등 인스턴스 프로파일 관리 권한. 프로파일을 Terraform 이 만들어 EC2NodeClass 의 instanceProfile 로 지정한다
#     (EC2NodeClass 는 role 과 instanceProfile 중 하나만 적는다). 컨트롤러가 IAM 을 만들 수 있는 권한을 갖지 않는다 = 최소 권한.
#   - **제외**: ZonalShift(기본 꺼짐).
#   - 공식 v1.15.4 CloudFormation 템플릿과 문장 단위로 대조했다(2026-12-11): 노드 수명주기 6문장·PassRole·EKS 조회·읽기 조회 3문장은 액션이 같고,
#     iam:GetInstanceProfile 은 우리 프로파일 하나로 좁혔다. 그래도 EC2NodeClass 가 Ready 가 되지 않고 AccessDenied 가 나오면 컨트롤러 로그의 거부된 동작을 보고 추가한다.
# 정책의 조건 키(aws:ResourceTag/kubernetes.io/cluster/<이름>=owned, karpenter.sh/nodepool 등)는 "Karpenter 가 만든 EC2 만 지우고 태그할 수 있게" 한다.
#   즉 MNG 노드나 다른 EC2 를 종료할 수 없다.
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  # EC2NodeClass(Config 리포 platform/karpenter-config)와 Terraform 이 같은 이름을 쓴다. 바꾸면 양쪽을 같이 고친다.
  karpenter_node_role_name = "${var.name_prefix}-karpenter-node"
  karpenter_discovery_tag  = "karpenter.sh/discovery"
}

# --- 노드 역할·인스턴스 프로파일·Access Entry ---------------------------------------------------------------------------------------
# 신뢰 정책·정책 4개는 MNG 노드 역할(nodes.tf)과 같다. 역할만 분리한다.
resource "aws_iam_role" "karpenter_node" {
  name               = local.karpenter_node_role_name
  description        = "Role for nodes launched by Karpenter (kubelet, CNI, ECR pull, SSM)"
  assume_role_policy = data.aws_iam_policy_document.eks_node_trust.json

  tags = {
    Name = local.karpenter_node_role_name
  }
}

resource "aws_iam_role_policy_attachment" "karpenter_node" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly",
    "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore",
  ])

  role       = aws_iam_role.karpenter_node.name
  policy_arn = each.value
}

# EC2 에 역할을 붙이는 그릇. EC2NodeClass 의 spec.instanceProfile 이 이 이름을 가리킨다.
resource "aws_iam_instance_profile" "karpenter_node" {
  name = local.karpenter_node_role_name
  role = aws_iam_role.karpenter_node.name

  tags = {
    Name = local.karpenter_node_role_name
  }
}

# 노드의 kubelet 이 클러스터에 인증하는 길. EC2_LINUX 는 "이 역할로 온 EC2 는 system:nodes 그룹의 노드" 라는 매핑을 EKS 가 자동으로 해 준다.
resource "aws_eks_access_entry" "karpenter_node" {
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = aws_iam_role.karpenter_node.arn
  type          = "EC2_LINUX"

  tags = {
    Name = "${var.name_prefix}-karpenter-node"
  }
}

# --- 컨트롤러 역할 ---------------------------------------------------------------------------------------------------------------------
data "aws_iam_policy_document" "karpenter_controller" {
  # 인스턴스를 만들 때 "참조만 하는" 리소스(이미지, 서브넷, SG 등). 조건 없이 리전 안으로만 제한.
  statement {
    sid     = "AllowScopedEC2InstanceAccessActions"
    effect  = "Allow"
    actions = ["ec2:RunInstances", "ec2:CreateFleet"]
    resources = [
      "arn:${local.partition}:ec2:${var.aws_region}::image/*",
      "arn:${local.partition}:ec2:${var.aws_region}::snapshot/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:security-group/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:subnet/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:capacity-reservation/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:placement-group/*",
    ]
  }

  # Karpenter 가 만든 Launch Template 만 인스턴스 생성에 쓴다.
  statement {
    sid       = "AllowScopedEC2LaunchTemplateAccessActions"
    effect    = "Allow"
    actions   = ["ec2:RunInstances", "ec2:CreateFleet"]
    resources = ["arn:${local.partition}:ec2:${var.aws_region}:*:launch-template/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/kubernetes.io/cluster/${var.name_prefix}"
      values   = ["owned"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  # 새로 만드는 리소스에는 요청 시점에 클러스터 태그와 nodepool 태그가 반드시 붙어야 한다(이 태그가 아래 삭제·태그 권한의 조건이 된다).
  statement {
    sid     = "AllowScopedEC2InstanceActionsWithTags"
    effect  = "Allow"
    actions = ["ec2:RunInstances", "ec2:CreateFleet", "ec2:CreateLaunchTemplate"]
    resources = [
      "arn:${local.partition}:ec2:${var.aws_region}:*:fleet/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:instance/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:volume/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:network-interface/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:launch-template/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:spot-instances-request/*",
    ]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/kubernetes.io/cluster/${var.name_prefix}"
      values   = ["owned"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/eks:eks-cluster-name"
      values   = [var.name_prefix]
    }
    condition {
      test     = "StringLike"
      variable = "aws:RequestTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  # 생성 직후의 태그 달기(위 조건과 같고, 생성 동작 3가지에서만).
  statement {
    sid     = "AllowScopedResourceCreationTagging"
    effect  = "Allow"
    actions = ["ec2:CreateTags"]
    resources = [
      "arn:${local.partition}:ec2:${var.aws_region}:*:fleet/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:instance/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:volume/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:network-interface/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:launch-template/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:spot-instances-request/*",
    ]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/kubernetes.io/cluster/${var.name_prefix}"
      values   = ["owned"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/eks:eks-cluster-name"
      values   = [var.name_prefix]
    }
    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values   = ["RunInstances", "CreateFleet", "CreateLaunchTemplate"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:RequestTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  # 이미 있는 인스턴스의 태그 갱신(NodeClaim 이름 등). Karpenter 인스턴스에 한정, 바꿀 수 있는 키도 제한.
  statement {
    sid       = "AllowScopedResourceTagging"
    effect    = "Allow"
    actions   = ["ec2:CreateTags"]
    resources = ["arn:${local.partition}:ec2:${var.aws_region}:*:instance/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/kubernetes.io/cluster/${var.name_prefix}"
      values   = ["owned"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "aws:RequestTag/eks:eks-cluster-name"
      values   = [var.name_prefix]
    }
    condition {
      test     = "ForAllValues:StringEquals"
      variable = "aws:TagKeys"
      values   = ["eks:eks-cluster-name", "karpenter.sh/nodeclaim", "Name"]
    }
  }

  # 삭제·재부팅은 Karpenter 가 만든 것(클러스터 태그 + nodepool 태그)만. MNG 노드는 이 조건에 맞지 않아 종료할 수 없다.
  statement {
    sid     = "AllowScopedDeletion"
    effect  = "Allow"
    actions = ["ec2:TerminateInstances", "ec2:RebootInstances", "ec2:DeleteLaunchTemplate"]
    resources = [
      "arn:${local.partition}:ec2:${var.aws_region}:*:instance/*",
      "arn:${local.partition}:ec2:${var.aws_region}:*:launch-template/*",
    ]

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/kubernetes.io/cluster/${var.name_prefix}"
      values   = ["owned"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  # 노드 역할을 EC2 에 넘기는 권한. 우리 노드 역할 하나, 대상 서비스는 EC2 뿐.
  statement {
    sid       = "AllowPassingInstanceRole"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.karpenter_node.arn]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }

  # 인스턴스 프로파일은 Terraform 이 만든다. 컨트롤러는 읽기만 한다. 공식 v1.15.4 템플릿(ResourceDiscoveryPolicy)과의 대조(2026-12-11):
  #   iam:GetInstanceProfile  공식은 instance-profile/* 전체. 우리는 **우리 프로파일 하나**로 좁혔다(EC2NodeClass 가 가리키는 것은 이것뿐).
  #   iam:ListInstanceProfiles 공식과 같다(리소스 지정이 불가능한 읽기 API, 변경 없음). 프로파일 모드에서도 가비지 컬렉션이 호출할 수 있어 둔다.
  #   iam:PassRole            공식과 같은 조건(대상 서비스 ec2.amazonaws.com 만) + 노드 역할 하나로 좁힘.
  #   공식에 있고 우리에 없는 iam: 은 프로파일 **변경** 5개(Create, Tag, AddRole, RemoveRole, Delete)뿐이다 — Terraform 이 프로파일을 관리하므로 일부러 뺐다.
  statement {
    sid       = "AllowReadingOwnInstanceProfile"
    effect    = "Allow"
    actions   = ["iam:GetInstanceProfile"]
    resources = [aws_iam_instance_profile.karpenter_node.arn]
  }

  statement {
    sid       = "AllowUnscopedInstanceProfileListAction"
    effect    = "Allow"
    actions   = ["iam:ListInstanceProfiles"]
    resources = ["*"]
  }

  # 클러스터 엔드포인트 탐색(settings.clusterEndpoint 를 따로 주지 않는다).
  statement {
    sid       = "AllowAPIServerEndpointDiscovery"
    effect    = "Allow"
    actions   = ["eks:DescribeCluster"]
    resources = [aws_eks_cluster.this.arn]
  }

  # 읽기 전용 탐색: 인스턴스 유형·서브넷·SG·이미지·가격.
  statement {
    sid    = "AllowRegionalReadActions"
    effect = "Allow"
    actions = [
      "ec2:DescribeCapacityReservations",
      "ec2:DescribeImages",
      "ec2:DescribeInstances",
      "ec2:DescribeInstanceStatus",
      "ec2:DescribeInstanceTypeOfferings",
      "ec2:DescribeInstanceTypes",
      "ec2:DescribeLaunchTemplates",
      "ec2:DescribePlacementGroups",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeSpotPriceHistory",
      "ec2:DescribeSubnets",
    ]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.aws_region]
    }
  }

  # EKS 최적화 AMI 의 ID 를 SSM 공개 파라미터에서 읽는다(EC2NodeClass 의 amiSelectorTerms alias).
  statement {
    sid       = "AllowSSMReadActions"
    effect    = "Allow"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:${local.partition}:ssm:${var.aws_region}::parameter/aws/service/*"]
  }

  # 가격 조회(가장 싼 유형 선택). 이 API 는 리소스 수준 권한이 없다.
  statement {
    sid       = "AllowPricingReadActions"
    effect    = "Allow"
    actions   = ["pricing:GetProducts"]
    resources = ["*"]
  }
}

resource "aws_iam_role" "karpenter_controller" {
  name               = "${var.name_prefix}-karpenter-controller"
  description        = "Pod Identity role for the Karpenter controller (SA ${local.karpenter_namespace}/${local.karpenter_service_account}): launch and terminate Karpenter-owned EC2 only"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json

  tags = {
    Name = "${var.name_prefix}-karpenter-controller"
  }
}

resource "aws_iam_role_policy" "karpenter_controller" {
  name   = "karpenter-controller"
  role   = aws_iam_role.karpenter_controller.name
  policy = data.aws_iam_policy_document.karpenter_controller.json
}

resource "aws_eks_pod_identity_association" "karpenter_controller" {
  cluster_name    = aws_eks_cluster.this.name
  namespace       = local.karpenter_namespace
  service_account = local.karpenter_service_account
  role_arn        = aws_iam_role.karpenter_controller.arn

  tags = {
    Name = "${var.name_prefix}-karpenter-controller"
  }
}

# --- 탐색 태그: EKS 가 만든 클러스터 SG ---------------------------------------------------------------------------------------------
# EC2NodeClass 의 securityGroupSelectorTerms 가 태그 karpenter.sh/discovery=<클러스터 이름> 인 SG 전부를 노드에 붙인다.
# 클러스터 SG(EKS 생성: 노드 ↔ 컨트롤 플레인·노드 ↔ 노드)와 node SG(network 스택이 태그를 단다: ALB → 노드 앱 포트, RDS 접근 근거)가 둘 다 필요하다.
# MNG 의 Launch Template 이 이 둘을 명시해 붙이는 것(nodes.tf)과 같은 구성이다.
# aws_ec2_tag: 이 SG 는 EKS 가 만들었으므로 Terraform 이 소유하지 않는다. 태그 하나만 따로 관리한다.
resource "aws_ec2_tag" "cluster_sg_discovery" {
  resource_id = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  key         = local.karpenter_discovery_tag
  value       = var.name_prefix
}
