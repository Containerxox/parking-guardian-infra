# 자격 증명·프로필은 코드에 없다. AWS CLI 와 같은 기본 체인을 쓰고 프로필은 AWS_PROFILE 환경변수로 고른다.
# 실행 전 `aws sts get-caller-identity` 로 계정을 확인한다(README "인증").
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project_name
      Environment = "shared"
      ManagedBy   = "terraform"
      Stack       = "shared"
    }
  }
}
