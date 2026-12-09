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
data "terraform_remote_state" "network" {
  backend = "s3"

  config = {
    bucket = local.state_bucket
    key    = "prod/network/terraform.tfstate"
    region = var.aws_region
  }
}

data "terraform_remote_state" "data" {
  backend = "s3"

  config = {
    bucket = local.state_bucket
    key    = "prod/data/terraform.tfstate"
    region = var.aws_region
  }
}

data "terraform_remote_state" "cluster" {
  backend = "s3"

  config = {
    bucket = local.state_bucket
    key    = "prod/cluster/terraform.tfstate"
    region = var.aws_region
  }
}

module "platform" {
  source = "../../../modules/platform"

  aws_region                   = var.aws_region
  name_prefix                  = local.name_prefix
  cluster_name                 = data.terraform_remote_state.cluster.outputs.cluster_name
  vpc_id                       = data.terraform_remote_state.network.outputs.vpc_id
  alb_controller_chart_version = var.alb_controller_chart_version
  app_secret_arn               = data.terraform_remote_state.data.outputs.secret_arns["app"]
  seed_secret_arn              = data.terraform_remote_state.data.outputs.secret_arns["seed"]
  rds_secret_arn               = data.terraform_remote_state.data.outputs.db_master_secret_arn
  grafana_secret_arn           = data.terraform_remote_state.data.outputs.secret_arns["grafana"]
  slack_secret_arn             = data.terraform_remote_state.data.outputs.secret_arns["slack"]
  eso_chart_version            = var.eso_chart_version
  argocd_chart_version         = var.argocd_chart_version
  helm_timeout_seconds         = var.helm_timeout_seconds
}
