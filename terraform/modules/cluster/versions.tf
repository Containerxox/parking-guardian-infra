# cluster 모듈: EKS 컨트롤 플레인, 노드 그룹, NAT Gateway, Add-on, 워크로드 IAM 역할(Pod Identity).
# 비용이 큰 묶음이라 network·data 와 따로 켜고 끈다. backend 와 provider 설정은 환경 폴더(envs/<환경>/cluster)가 가진다.

terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
