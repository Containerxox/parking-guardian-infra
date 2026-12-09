variable "aws_region" {
  description = "리전. 장비와 관리자가 모두 한국이므로 서울."
  type        = string
}

variable "project_name" {
  description = "프로젝트 이름. Project 태그와 State 버킷 이름(<project_name>-tfstate-<계정 ID>)에 쓴다. bootstrap 의 project_name 과 같아야 한다."
  type        = string
}

variable "azs" {
  description = <<-EOT
    사용할 가용 영역(AZ)의 끝 글자 목록. 서울은 a, c. 서브넷 대역은 이 순서(0, 1, ...)대로 vpc_cidr 안에서 자동으로 잘라 낸다.
    NAT Gateway 를 AZ 마다 두는 환경(prod)과 하나만 두는 환경(dev)이 모두 같은 AZ 목록을 쓴다.
  EOT
  type        = list(string)
}

variable "vpc_cidr" {
  description = <<-EOT
    VPC 의 사설 IP 범위. /16 = 65,536 개. 기본값이 없다: 환경마다 겹치지 않는 값을 직접 넣는다(dev 와 prod 는 서로 겹치지 않는 다른 대역을 쓴다).
    EKS 의 VPC CNI 는 Pod 하나마다 VPC IP 를 하나씩 쓰므로 넉넉하게 잡는다.
    /16 안에서 Private App /20 ×(AZ 수), Public /24 ×(AZ 수), DB /24 ×(AZ 수)를 자동으로 잘라 낸다(locals.tf).
  EOT
  type        = string
}

variable "alb_ingress_cidrs" {
  description = <<-EOT
    ALB 의 80·443 을 열어 주는 IPv4 CIDR 목록. **기본값이 없다 — 반드시 직접 지정해야 한다.**
    평소: 허용할 공인 IP 의 /32 를 terraform.tfvars(gitignore)에 적는다(예: IP 하나를 /32 로 표기).
    전체 공개가 정말 필요하면 ["0.0.0.0/0"] 를 명시해서 적는다(운영 공개 시점의 의도된 선택이어야 한다).
    주의: 제한하면 현장 장비(Raspberry Pi)도 그 IP 가 아니면 접속하지 못한다. 공인 IP 가 바뀌면 이 값을 고쳐 다시 apply 한다(README 의 복구 절차).
    규칙을 먼저 만들고(create_before_destroy) 옛 규칙을 지우므로 값을 바꿔도 접속이 끊기는 틈이 없다.
  EOT
  type        = list(string)
}

variable "app_ports" {
  description = "ALB 가 Pod 로 보내는 컨테이너 포트. 키는 규칙 이름, 값은 포트. Backend Flask 5000, Frontend nginx(비특권 이미지) 8080."
  type        = map(number)
}
