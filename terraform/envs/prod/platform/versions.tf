# prod/platform 폴더: 모듈 modules/platform 을 prod 환경으로 부른다. 이 폴더가 곧 환경 하나의 State 하나다.
# 실제 설정값은 이 폴더의 terraform.tfvars(Git 제외)에 있다. 이 폴더의 .tf 에는 값이 없고 이름·설명·타입·검증만 있다.
# prod: 운영용. AZ 마다 NAT, RDS Multi-AZ, 삭제 보호. 이 저장소의 계획 단계에서는 validate 와 가능한 범위의 plan 까지만 하고 apply 하지 않는다.
# State 위치: <State 버킷>/prod/platform/terraform.tfstate. key 는 코드에 고정해서(변수 아님) 이 폴더가 다른 환경의 State 를 쓸 수 없게 한다.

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

  # bucket / region / encrypt / use_lockfile 은 init 때 파일로 받는다:
  #   terraform init -backend-config=../../../backend.hcl      (backend.hcl 에는 계정 ID 가 있어 Git 에 없다)
  backend "s3" {
    key = "prod/platform/terraform.tfstate"
  }
}
