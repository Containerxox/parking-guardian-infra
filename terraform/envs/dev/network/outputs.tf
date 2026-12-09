# 다음 폴더(data, cluster, platform)가 terraform_remote_state 로 읽는 값. 모듈 출력을 그대로 내보낸다.

output "vpc_id" {
  value = module.network.vpc_id
}

output "vpc_cidr" {
  value = module.network.vpc_cidr
}

output "public_subnet_ids" {
  value = module.network.public_subnet_ids
}

output "public_subnet_ids_by_az" {
  value = module.network.public_subnet_ids_by_az
}

output "private_app_subnet_ids" {
  value = module.network.private_app_subnet_ids
}

output "private_db_subnet_ids" {
  value = module.network.private_db_subnet_ids
}

output "private_app_route_table_ids" {
  value = module.network.private_app_route_table_ids
}

output "azs" {
  value = module.network.azs
}

output "s3_endpoint_prefix_list_id" {
  value = module.network.s3_endpoint_prefix_list_id
}

output "alb_security_group_id" {
  value = module.network.alb_security_group_id
}

output "node_security_group_id" {
  value = module.network.node_security_group_id
}

output "rds_security_group_id" {
  value = module.network.rds_security_group_id
}
