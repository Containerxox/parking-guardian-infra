# network 모듈: VPC, Subnet, 라우트, S3 Gateway Endpoint, 보안그룹.
# 수명이 길고 비용이 0 인 것만 둔다. 비용이 드는 NAT Gateway 는 cluster 모듈 소속이다.
# 모듈에는 backend(State 위치)와 provider 설정이 없다. 그것은 이 모듈을 부르는 환경 폴더(envs/<환경>/network)가 가진다.

terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
