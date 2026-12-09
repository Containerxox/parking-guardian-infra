# 다음 스택(data, cluster, platform)이 tfvars 로 받아 쓰는 값 (architecture.md 6.4 표).
# 스택 사이 값 전달은 terraform_remote_state 가 아니라 출력값 → 변수.

output "vpc_id" {
  description = "VPC ID. data(RDS 서브넷 그룹·SG), cluster(EKS), platform(ALB Controller) 모듈이 쓴다."
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "VPC CIDR. SG 규칙이나 이후 VPC 피어링 계획에 참고."
  value       = aws_vpc.this.cidr_block
}

# Subnet ID. for_each 리소스는 map 이므로 values() 로 리스트를 만든다. 키("a","c") 순으로 정렬된다.
output "public_subnet_ids" {
  description = "Public Subnet ID 목록(azs 순서). cluster 모듈(EKS)."
  value       = [for az in var.azs : aws_subnet.public[az].id]
}

output "public_subnet_ids_by_az" {
  description = "AZ 끝 글자 → Public Subnet ID. cluster 모듈이 NAT Gateway 를 둘 위치(단일 NAT 는 첫 AZ, AZ별 NAT 는 모두)."
  value       = { for az in var.azs : az => aws_subnet.public[az].id }
}

output "private_app_subnet_ids" {
  description = "Private App Subnet ID 목록(azs 순서). cluster 모듈(EKS 노드 그룹)."
  value       = [for az in var.azs : aws_subnet.private_app[az].id]
}

output "private_db_subnet_ids" {
  description = "Private DB Subnet ID 목록(azs 순서). data 모듈(RDS 서브넷 그룹)."
  value       = [for az in var.azs : aws_subnet.private_db[az].id]
}

# cluster 스택이 NAT Gateway 를 만든 뒤 이 테이블에 0.0.0.0/0 → NAT 경로(aws_route)를 추가한다.
output "private_app_route_table_ids" {
  description = "AZ 끝 글자 → Private App 경로표 ID. cluster 모듈이 각 경로표에 NAT 경로를 넣는다."
  value       = { for az in var.azs : az => aws_route_table.private_app[az].id }
}

output "azs" {
  description = "사용 중인 AZ 끝 글자 목록. cluster 모듈이 NAT·경로를 AZ별로 만들 때 쓴다."
  value       = var.azs
}

# S3 prefix list ID. "S3 의 IP 대역" 을 가리키는 AWS 관리 목록(pl-xxxx).
# 노드 SG 의 아웃바운드를 좁힐 때 "S3 로 가는 443" 을 CIDR 대신 이 ID 로 적을 수 있다.
output "s3_endpoint_prefix_list_id" {
  description = "S3 Gateway Endpoint 의 prefix list ID. SG 규칙에서 S3 목적지를 지정할 때."
  value       = aws_vpc_endpoint.s3.prefix_list_id
}

# SG ID 3개 (architecture.md 6.4 표).
output "alb_security_group_id" {
  description = "alb SG. config 리포 Ingress 의 alb.ingress.kubernetes.io/security-groups 어노테이션."
  value       = aws_security_group.alb.id
}

output "node_security_group_id" {
  description = "node SG. cluster 스택 노드 그룹의 추가 SG."
  value       = aws_security_group.node.id
}

output "rds_security_group_id" {
  description = "rds SG. data 스택 RDS 인스턴스."
  value       = aws_security_group.rds.id
}
