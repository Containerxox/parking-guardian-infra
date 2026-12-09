locals {
  env         = "prod"
  name_prefix = "pg-prod" # 환경 분리를 위한 고정값(변수 아님): 다른 환경 이름이 섞이지 않게 코드에 둔다.

  # 클러스터 관리자: IAM 사용자 "이름"만 받아 ARN 을 만든다(계정 ID 를 사람이 적지 않는다).
  # 빈 목록이면 지금 Terraform 을 실행하는 IAM 사용자를 자동으로 쓴다(실행 신원의 ARN 에서 이름만 뽑는다. 경로는 뺀다).
  # 루트 계정·역할로 실행하면 이름을 뽑을 수 없어 목록이 비고, cluster 모듈의 검증이 "관리자가 없다"고 중단시킨다.
  caller_user_name = try(regex("^arn:aws:iam::[0-9]{12}:user/(?:.*/)?([^/]+)$", data.aws_caller_identity.current.arn)[0], null)
  admin_user_names = length(var.admin_user_names) > 0 ? var.admin_user_names : (local.caller_user_name == null ? [] : [local.caller_user_name])
  admin_principal_arns = [
    for n in local.admin_user_names : "arn:aws:iam::${data.aws_caller_identity.current.account_id}:user/${n}"
  ]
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

module "cluster" {
  source = "../../../modules/cluster"

  aws_region                  = var.aws_region
  name_prefix                 = local.name_prefix
  public_subnet_ids_by_az     = data.terraform_remote_state.network.outputs.public_subnet_ids_by_az
  private_app_route_table_ids = data.terraform_remote_state.network.outputs.private_app_route_table_ids
  nat_gateway_mode            = var.nat_gateway_mode
  admin_principal_arns        = local.admin_principal_arns
  private_app_subnet_ids      = data.terraform_remote_state.network.outputs.private_app_subnet_ids
  eks_version                 = var.eks_version
  eks_public_access_cidrs     = var.eks_public_access_cidrs
  eks_cluster_log_types       = var.eks_cluster_log_types
  node_security_group_id      = data.terraform_remote_state.network.outputs.node_security_group_id
  node_instance_type          = var.node_instance_type
  node_disk_gb                = var.node_disk_gb
  node_desired_size           = var.node_desired_size
  node_min_size               = var.node_min_size
  node_max_size               = var.node_max_size
  log_retention_days          = var.log_retention_days
  photos_bucket_arn           = data.terraform_remote_state.data.outputs.photos_bucket_arn
  models_bucket_arn           = data.terraform_remote_state.data.outputs.models_bucket_arn
  judgement_queue_arn         = data.terraform_remote_state.data.outputs.judgement_queue_arn
  judgement_dlq_arn           = data.terraform_remote_state.data.outputs.judgement_dlq_arn
  eks_service_ipv4_cidr       = var.eks_service_ipv4_cidr
  node_ami_type               = var.node_ami_type
  node_capacity_type          = var.node_capacity_type
  node_max_unavailable        = var.node_max_unavailable
  cloudwatch_addon_version    = var.cloudwatch_addon_version
  cloudwatch_agent_resources  = var.cloudwatch_agent_resources
}
