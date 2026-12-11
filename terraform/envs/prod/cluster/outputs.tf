# platform 폴더와 운영 확인(kubectl 설정 등)이 읽는 값.

output "nat_public_ips" {
  value = module.cluster.nat_public_ips
}

output "nat_gateway_ids" {
  value = module.cluster.nat_gateway_ids
}

output "cluster_name" {
  value = module.cluster.cluster_name
}

output "cluster_endpoint" {
  value = module.cluster.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  value = module.cluster.cluster_certificate_authority_data
}

output "cluster_security_group_id" {
  value = module.cluster.cluster_security_group_id
}

output "cluster_version" {
  value = module.cluster.cluster_version
}

output "node_group_name" {
  value = module.cluster.node_group_name
}

output "node_role_arn" {
  value = module.cluster.node_role_arn
}

output "backend_role_arn" {
  value = module.cluster.backend_role_arn
}

output "karpenter_instance_profile_name" {
  value = module.cluster.karpenter_instance_profile_name
}

output "karpenter_controller_role_arn" {
  value = module.cluster.karpenter_controller_role_arn
}
