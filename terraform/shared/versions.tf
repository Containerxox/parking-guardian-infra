# shared 스택: 계정 하나에 하나뿐인 공통 자원. 수명이 가장 길어서 환경(dev, prod)을 지워도 남는다.
#   - GitHub Actions 용 OIDC Provider 와 IAM 역할(dev 용, prod 용)
#   - ECR 이미지 저장소 (dev 에서 검증한 같은 이미지를 prod 가 쓴다)
#   - Route 53 Hosted Zone (하위 도메인 위임 영역. NS 는 가비아에 한 번 등록하면 바뀌면 안 된다)
#   - Budget (계정 단위 월 비용 경보)
# State: <State 버킷>/shared/terraform.tfstate. 환경 스택은 이 State 의 출력값(Zone ID, ECR 주소 등)을 읽기 전용으로 쓴다.

terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # bucket / region / encrypt / use_lockfile 은 init 때 파일로 받는다: terraform init -backend-config=../backend.hcl
  # (backend.hcl 에는 계정 ID 가 들어가서 Git 에 없다.) key 는 코드에 고정한다. backend 블록은 변수를 쓸 수 없다.
  backend "s3" {
    key = "shared/terraform.tfstate"
  }
}
