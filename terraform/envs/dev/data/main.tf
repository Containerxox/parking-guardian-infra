locals {
  env         = "dev"
  name_prefix = "pg-dev" # 환경 분리를 위한 고정값(변수 아님): 다른 환경 이름이 섞이지 않게 코드에 둔다.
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
    key    = "dev/network/terraform.tfstate"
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

module "data" {
  source = "../../../modules/data"

  aws_region                               = var.aws_region
  name_prefix                              = local.name_prefix
  secret_recovery_window_days              = var.secret_recovery_window_days
  private_db_subnet_ids                    = data.terraform_remote_state.network.outputs.private_db_subnet_ids
  rds_security_group_id                    = data.terraform_remote_state.network.outputs.rds_security_group_id
  db_instance_class                        = var.db_instance_class
  db_allocated_storage_gb                  = var.db_allocated_storage_gb
  db_name                                  = var.db_name
  db_master_username                       = var.db_master_username
  db_backup_retention_days                 = var.db_backup_retention_days
  db_deletion_protection                   = var.db_deletion_protection
  judgement_visibility_timeout_seconds     = var.judgement_visibility_timeout_seconds
  judgement_max_receive_count              = var.judgement_max_receive_count
  judgement_retention_days                 = var.judgement_retention_days
  inbox_retention_days                     = var.inbox_retention_days
  db_multi_az                              = var.db_multi_az
  app_fqdn                                 = "dev.${data.terraform_remote_state.shared.outputs.route53_zone_name}"
  zone_id                                  = data.terraform_remote_state.shared.outputs.route53_zone_id
  db_engine_version                        = var.db_engine_version
  db_backup_window                         = var.db_backup_window
  db_maintenance_window                    = var.db_maintenance_window
  judgement_dlq_visibility_timeout_seconds = var.judgement_dlq_visibility_timeout_seconds
  alb_logs_retention_days                  = var.alb_logs_retention_days
  loki_chunk_expire_days                   = var.loki_chunk_expire_days
}
