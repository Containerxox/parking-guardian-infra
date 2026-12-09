locals {
  env         = "prod"
  name_prefix = "pg-prod" # 환경 분리를 위한 고정값(변수 아님): 다른 환경 이름이 섞이지 않게 코드에 둔다.
}

# State 버킷 이름: bootstrap 이 만든 이름 규칙과 같다(<project_name>-tfstate-<계정 ID>). 계정 ID 는 코드에 없고 지금 쓰는 신원에서 읽는다.
data "aws_caller_identity" "current" {}

locals {
  state_bucket = "${var.project_name}-tfstate-${data.aws_caller_identity.current.account_id}"
}

module "network" {
  source = "../../../modules/network"

  aws_region        = var.aws_region
  name_prefix       = local.name_prefix
  azs               = var.azs
  vpc_cidr          = var.vpc_cidr
  alb_ingress_cidrs = var.alb_ingress_cidrs
  app_ports         = var.app_ports
}
