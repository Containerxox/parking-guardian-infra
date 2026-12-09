# 자격 증명·프로필은 코드에 없다. AWS CLI 와 같은 기본 체인을 쓰고 프로필은 AWS_PROFILE 환경변수로 고른다(README "인증").
# 실행 전 항상 `aws sts get-caller-identity` 로 계정과 사용자를 확인한다.
provider "aws" {
  region = var.aws_region

  # 이 폴더의 모든 리소스에 자동으로 붙는 공통 태그. 비용을 환경별로 나눠 보고, 정리할 대상을 찾는 데 쓴다.
  # Environment 와 Stack 은 폴더 이름과 같은 고정값이다(환경 분리).
  default_tags {
    tags = {
      Project     = var.project_name
      Environment = "prod"
      ManagedBy   = "terraform"
      Stack       = "dns-record"
    }
  }
}
