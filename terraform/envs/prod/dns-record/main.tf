locals {
  env         = "prod"
  name_prefix = "pg-prod" # 환경 분리를 위한 고정값(변수 아님): 다른 환경 이름이 섞이지 않게 코드에 둔다.
}

# State 버킷 이름: bootstrap 이 만든 이름 규칙과 같다(<project_name>-tfstate-<계정 ID>). 계정 ID 는 코드에 없고 지금 쓰는 신원에서 읽는다.
data "aws_caller_identity" "current" {}

locals {
  state_bucket = "${var.project_name}-tfstate-${data.aws_caller_identity.current.account_id}"
}

# 앞 단계(같은 환경)와 계정 공통(shared)의 출력값을 읽는다(읽기 전용). 손으로 복사하지 않는다.
data "terraform_remote_state" "data" {
  backend = "s3"

  config = {
    bucket = local.state_bucket
    key    = "prod/data/terraform.tfstate"
    region = var.aws_region
  }
}

data "terraform_remote_state" "shared" {
  backend = "s3"

  config = {
    bucket = local.state_bucket
    key    = "shared/terraform.tfstate"
    region = var.aws_region
  }
}

module "dns_record" {
  source = "../../../modules/dns-record"

  name_prefix = local.name_prefix
  zone_id     = data.terraform_remote_state.shared.outputs.route53_zone_id
  app_fqdn    = data.terraform_remote_state.data.outputs.app_fqdn
}
