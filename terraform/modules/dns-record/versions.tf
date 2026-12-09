# dns-record 모듈: 서비스 호스트 이름 → ALB 레코드. backend 와 provider 설정은 환경 폴더가 가진다.

terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
