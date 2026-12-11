# --- nat ---
output "nat_public_ips" {
  description = "AZ 끝 글자 → NAT 의 고정 공인 IP. 노드·Pod 의 아웃바운드 트래픽이 외부에 보이는 주소. 외부 서비스 IP 허용 목록용. single 모드는 항목이 하나, per_az 는 AZ 수만큼."
  value       = { for az, ip in aws_eip.nat : az => ip.public_ip }
}

output "nat_gateway_ids" {
  description = "AZ 끝 글자 → NAT Gateway ID. 개수 확인(dev 1개, prod AZ 수)과 plan 검증 스크립트용."
  value       = { for az, n in aws_nat_gateway.this : az => n.id }
}

# --- eks ---
output "cluster_name" {
  description = "EKS 클러스터 이름. platform 스택(helm provider), config 리포(aws eks update-kubeconfig --name)."
  value       = aws_eks_cluster.this.name
}

output "cluster_endpoint" {
  description = "API 서버 엔드포인트. platform 스택 helm/kubernetes provider."
  value       = aws_eks_cluster.this.endpoint
}

output "cluster_certificate_authority_data" {
  description = "API 서버 CA(base64). platform 스택 provider."
  value       = aws_eks_cluster.this.certificate_authority[0].data
}

output "cluster_security_group_id" {
  description = "EKS 가 만든 클러스터 SG. 컨트롤 플레인 ENI 와 노드에 붙는다(network 의 node SG 와 별개)."
  value       = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
}

output "cluster_version" {
  description = "실제 Kubernetes 버전(플랫폼 버전은 콘솔)."
  value       = aws_eks_cluster.this.version
}

# --- nodes ---
output "node_group_name" {
  description = "관리형 노드 그룹 이름. aws eks update-nodegroup-config --scaling-config 로 노드 수를 바꿀 때."
  value       = aws_eks_node_group.main.node_group_name
}

output "node_role_arn" {
  description = "노드 IAM 역할 ARN. 참고용(Pod 권한은 Pod Identity 역할이 따로)."
  value       = aws_iam_role.eks_node.arn
}

# --- iam ---
output "backend_role_arn" {
  description = "backend Pod Identity 역할 ARN. 참고용(config 리포에는 넣지 않는다. 연결은 이름으로 된다)."
  value       = aws_iam_role.backend.arn
}

# --- karpenter ---
output "karpenter_node_role_name" {
  description = "Karpenter 가 만든 노드가 쓰는 IAM 역할 이름. EC2NodeClass(Config 리포 platform/karpenter-config)의 instanceProfile 과 이름이 같다."
  value       = aws_iam_role.karpenter_node.name
}

output "karpenter_instance_profile_name" {
  description = "EC2NodeClass spec.instanceProfile 에 적을 인스턴스 프로파일 이름(= 노드 역할 이름)."
  value       = aws_iam_instance_profile.karpenter_node.name
}

output "karpenter_controller_role_arn" {
  description = "Karpenter 컨트롤러의 Pod Identity 역할 ARN(확인용. Pod Identity 연결은 이 스택이 만든다)."
  value       = aws_iam_role.karpenter_controller.arn
}
