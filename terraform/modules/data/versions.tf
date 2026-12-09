# data 모듈: RDS, S3(photos, models, ALB 로그), SQS FIFO + DLQ, Secrets Manager 상자, ACM 인증서(환경 호스트).
# 계정 공통 자원(ECR, OIDC, Route 53 Hosted Zone, Budget)은 shared 에 있다. 이 모듈은 환경 하나의 데이터 계층이다.
# backend 와 provider 설정은 환경 폴더(envs/<환경>/data)가 가진다.

terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
