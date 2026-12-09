variable "aws_region" {
  description = "리전. 장비와 관리자가 모두 한국이므로 서울."
  type        = string
}

variable "name_prefix" {
  description = "이 환경의 리소스 이름 접두어. 예: pg-dev, pg-prod. EKS 클러스터 이름도 이 값이다(Karpenter 가 같은 이름으로 서브넷을 찾는다)."
  type        = string
}

# ---------------------------------------------------------------------------
# network 모듈에서 받는 값. 환경 폴더가 terraform_remote_state 로 읽어 넣는다(손으로 복사하지 않는다).
# ---------------------------------------------------------------------------
variable "public_subnet_ids_by_az" {
  description = "network 출력 public_subnet_ids_by_az (AZ 끝 글자 → ID). NAT Gateway 를 이 Public Subnet 에 둔다."
  type        = map(string)

  validation {
    condition     = length(var.public_subnet_ids_by_az) >= 1
    error_message = "public_subnet_ids_by_az 가 비어 있다."
  }
}

variable "private_app_route_table_ids" {
  description = "network 출력 private_app_route_table_ids (AZ 끝 글자 → 경로표 ID). 각 경로표에 0.0.0.0/0 → NAT 경로를 추가한다."
  type        = map(string)
}

variable "nat_gateway_mode" {
  description = <<-EOT
    NAT Gateway 배치.
      single : AZ 하나(첫 AZ)에 NAT 1개. 모든 AZ 의 경로표가 그 NAT 를 쓴다. 싸지만 그 AZ 가 장애면 다른 AZ 의 노드·Pod 도 밖으로 못 나간다(dev).
      per_az : AZ 마다 NAT 1개. 각 AZ 의 경로표는 같은 AZ 의 NAT 만 쓴다. 한 AZ 가 죽어도 다른 AZ 는 영향이 없고 AZ 간 데이터 전송비도 줄지만 NAT 비용이 AZ 수만큼 늘어난다(prod).
    결정 R-001. 기본값이 없다: 환경마다 의도해서 정한다.
  EOT
  type        = string

  validation {
    condition     = contains(["single", "per_az"], var.nat_gateway_mode)
    error_message = "nat_gateway_mode 는 single 또는 per_az 이다."
  }
}

variable "admin_principal_arns" {
  description = <<-EOT
    클러스터 관리자 권한(AmazonEKSClusterAdminPolicy)을 줄 IAM 역할·사용자 ARN 목록(EKS access entry).
    "클러스터를 만든 사람에게만 자동으로 주는" 방식을 쓰지 않는다(bootstrap_cluster_creator_admin_permissions = false):
    누가 관리자인지가 코드에 남고, 다른 PC 에서도 같은 사용자라면 같은 권한을 얻는다.
    반드시 Terraform 과 kubectl 을 실행하는 IAM 사용자(platform 모듈의 Helm 설치도 이 신분으로 클러스터에 접속한다)를 포함한다.
    IAM 사용자 ARN(arn:aws:iam::<계정>:user/<이름>)을 기본으로 쓴다. 역할도 허용하지만 assumed-role 세션 ARN 은 안 된다.
  EOT
  type        = list(string)

  validation {
    condition     = length(var.admin_principal_arns) >= 1 && alltrue([for a in var.admin_principal_arns : can(regex("^arn:aws:iam::[0-9]{12}:(role|user)/", a))])
    error_message = "admin_principal_arns 는 IAM 사용자(또는 역할) ARN 을 하나 이상 적는다. 비우면 아무도 클러스터에 접속하지 못한다. 루트 계정으로 실행한 경우에는 자동 선택이 안 되므로 사용자 이름을 직접 지정한다."
  }
}

variable "private_app_subnet_ids" {
  description = "network 출력 private_app_subnet_ids. EKS 컨트롤 플레인 ENI 와 노드가 놓이는 Subnet(AZ a, c)."
  type        = list(string)

  validation {
    condition     = length(var.private_app_subnet_ids) >= 2
    error_message = "EKS 는 AZ 가 다른 Subnet 2개 이상이 필요하다."
  }
}

# ---------------------------------------------------------------------------
# EKS 클러스터 (architecture.md 4.3)
# ---------------------------------------------------------------------------
variable "eks_version" {
  description = <<-EOT
    Kubernetes 버전. 표준 지원 기간 안의 버전만(확장 지원은 시간당 6배). 2026-10-27 기준 표준 지원 1.34~1.37.
    1.35 를 고른 이유: 관리형 Add-on 6개가 모두 지원되고, 이 PC 의 kubectl 1.34 와 마이너 1 차이(허용 범위), 표준 지원 2027-03 까지.
  EOT
  type        = string
}

variable "eks_public_access_cidrs" {
  description = "API 서버 퍼블릭 엔드포인트에 접근할 수 있는 CIDR. 보통 관리자 PC 의 공인 IP/32. 기본값 없음(tfvars). IP 가 바뀌면 여기만 고치고 apply."
  type        = list(string)

  validation {
    condition     = length(var.eks_public_access_cidrs) > 0 && !contains(var.eks_public_access_cidrs, "0.0.0.0/0")
    error_message = "eks_public_access_cidrs 는 비울 수 없고 0.0.0.0/0 은 허용하지 않는다(API 서버가 인터넷에 열린다)."
  }
}

variable "eks_cluster_log_types" {
  description = "CloudWatch 로 보낼 컨트롤 플레인 로그. api, audit, authenticator, controllerManager, scheduler. 비우면 끔(기본. audit 는 하루 수백 MB 가 될 수 있어 비용). 디버깅 때 [\"api\", \"authenticator\"] 정도."
  type        = list(string)
}

variable "node_security_group_id" {
  description = "network 출력 node_security_group_id. 노드에 '추가' 로 붙는 SG(alb 에서 5000·8080 수신, 아웃바운드 전체). 클러스터 SG 는 EKS 가 따로 붙인다."
  type        = string
}

# ---------------------------------------------------------------------------
# 노드 그룹 (architecture.md 4.3)
# ---------------------------------------------------------------------------
variable "node_instance_type" {
  description = <<-EOT
    노드 인스턴스. 설계 4.3 은 m7i.large(2 vCPU, 8 GiB) 였으나 AWS Free 플랜은 Free Tier 적격 타입만 띄울 수 있다
    (2026-10-27 Auto Scaling 실패: "The specified instance type is not eligible for Free Tier").
    신규 계정에서 허용되는 타입을 먼저 확인해 정한다(타입이 정해지면 vCPU, 메모리, 노드당 최대 Pod 수가 함께 정해진다).
    flex 는 평균 사용률 40% 를 전제한 타입이라 추론이 CPU 를 오래 꽉 채우면 m7i.large 보다 느릴 수 있다. 측정 기록에 이 점을 적는다.
    유료 플랜으로 바꾸면 m7i.large 로 되돌린다(노드 그룹 재생성).
  EOT
  type        = string
}

variable "node_disk_gb" {
  description = "노드 루트 볼륨(gp3) 크기. Backend 이미지 2.9 GB + 캐시 레이어 + 로그. 설계 50 GB."
  type        = number
}

variable "node_desired_size" {
  description = "노드 수. 2 = AZ 분산 + Rolling 배포(새 backend 1000m 이 같은 노드엔 못 뜸)."
  type        = number
}

variable "node_min_size" {
  description = "최소 노드 수. 0 이면 desired 를 0 으로 내려 노드 비용만 끌 수 있다(클러스터는 유지)."
  type        = number
}

variable "node_max_size" {
  description = "최대 노드 수. 측정 때 3대째를 '새 노드(이미지 캐시 없음)' 로 쓴다."
  type        = number
}

# ---------------------------------------------------------------------------
# 관리형 Add-on / CloudWatch (architecture.md 4.10)
# ---------------------------------------------------------------------------
variable "log_retention_days" {
  description = "Container Insights 로그 그룹(application, dataplane, host, performance)의 보관 일수. 설계 7일."
  type        = number
}

# ---------------------------------------------------------------------------
# data 스택에서 받는 값 (architecture.md 6.4 표: cluster ← data). backend Pod Identity 정책의 리소스 ARN.
#   terraform -chdir=../data output -raw photos_bucket_arn
#   terraform -chdir=../data output -raw models_bucket_arn
# ---------------------------------------------------------------------------
variable "photos_bucket_arn" {
  description = "data 출력 photos_bucket_arn. backend(API)와 worker·relay 가 필요한 접두어(violations/*, inbox/*)에만 접근한다."
  type        = string
}

variable "models_bucket_arn" {
  description = "data 출력 models_bucket_arn. Worker 만 v*/ 의 모델을 List/Get(.pt 와 .onnx). backend(API)에는 주지 않는다."
  type        = string
}

# ---------------------------------------------------------------------------
# 판별 큐 (ADR 0019): data 모듈의 큐 ARN 과 Worker/Relay ServiceAccount.
#   terraform -chdir=../data output -raw judgement_queue_arn
#   terraform -chdir=../data output -raw judgement_dlq_arn
# ---------------------------------------------------------------------------
variable "judgement_queue_arn" {
  description = "data 출력 judgement_queue_arn. api 는 Send, Worker 는 Receive/Delete/ChangeVisibility, Relay 는 Send."
  type        = string
}

variable "judgement_dlq_arn" {
  description = "data 출력 judgement_dlq_arn. Relay 만 Receive/Delete/ChangeVisibility."
  type        = string
}

variable "eks_service_ipv4_cidr" {
  description = "쿠버네티스 Service(ClusterIP)가 쓰는 가상 IP 대역. VPC 대역과 겹치면 안 되고, 클러스터를 만든 뒤에는 바꿀 수 없다."
  type        = string

  validation {
    condition     = can(cidrhost(var.eks_service_ipv4_cidr, 0))
    error_message = "eks_service_ipv4_cidr 은 IPv4 CIDR 이어야 한다."
  }
}

variable "node_ami_type" {
  description = "노드 OS 이미지 종류(EKS 관리형 노드 그룹의 ami_type). 인스턴스 CPU 구조(x86/ARM)와 맞아야 한다."
  type        = string
}

variable "node_capacity_type" {
  description = "노드 구매 방식. ON_DEMAND(안정) 또는 SPOT(싸지만 회수될 수 있음)."
  type        = string

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.node_capacity_type)
    error_message = "node_capacity_type 은 ON_DEMAND 또는 SPOT 이다."
  }
}

variable "node_max_unavailable" {
  description = "노드 그룹을 업데이트할 때 동시에 교체할 수 있는 노드 수."
  type        = number

  validation {
    condition     = var.node_max_unavailable >= 1
    error_message = "node_max_unavailable 은 1 이상."
  }
}

variable "cloudwatch_addon_version" {
  description = "CloudWatch Observability 애드온 버전(EKS 애드온 버전 문자열). 고정해 두면 기본값 변화로 설정이 덮이지 않는다."
  type        = string
}

variable "cloudwatch_agent_resources" {
  description = "CloudWatch 에이전트 Pod 의 CPU·메모리 요청(requests)과 상한(limits). 노드 용량 대비 에이전트가 차지하는 몫을 정한다."
  type = object({
    requests = object({ cpu = string, memory = string })
    limits   = object({ cpu = string, memory = string })
  })
}