# platform 모듈: 클러스터 위에 올리는 기반 소프트웨어(Helm): AWS Load Balancer Controller, External Secrets Operator, Argo CD.
# helm provider 의 클러스터 접속 설정과 backend 는 환경 폴더(envs/<환경>/platform)가 가진다(모듈은 부모의 provider 를 쓴다).

terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0" # 3.x 는 kubernetes 설정이 블록이 아니라 "속성(= {...})" 문법이다
    }
  }
}
