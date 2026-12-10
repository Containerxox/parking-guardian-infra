# ---------------------------------------------------------------------------
# 관리형 Add-on 5개 (architecture.md 4.3). EKS 가 설치·업그레이드를 맡는 클러스터 구성요소.
#
#   vpc-cni                  Pod 에 VPC IP 를 주는 네트워크 플러그인(aws-node DaemonSet)
#   coredns                  클러스터 DNS(Service 이름 → ClusterIP)
#   kube-proxy               Service 트래픽을 Pod 로 돌리는 iptables 규칙
#   eks-pod-identity-agent   Pod 가 "자기 ServiceAccount 에 연결된 IAM 역할" 의 자격 증명을 받게 하는 노드 에이전트. iam.tf 의 전제
#   metrics-server           kubectl top, HPA 용 CPU·메모리 지표
#
# 메트릭은 Prometheus·Grafana(monitoring 스택), 로그는 이후 Loki + Grafana Alloy 가 맡는다. CloudWatch Observability 애드온(에이전트·Fluent Bit)은
# 기능이 겹치고 비용이 붙어서 두지 않는다(결정 R-012). EKS 컨트롤 플레인 로그(eks.tf)와 RDS·SQS·ALB 의 기본 CloudWatch 지표는 그대로다.
#
# 앞의 셋은 클러스터를 만들 때 EKS 가 "자체 관리(self-managed)" 상태로 이미 넣어 두었다. aws_eks_addon 으로 만들면 관리형으로
# 전환되는데, 이미 있는 오브젝트와 충돌하므로 resolve_conflicts_on_create = OVERWRITE 가 필요하다.
# 전환 뒤 업데이트는 PRESERVE: 우리가 configuration_values 로 바꾼 설정을 EKS 기본값이 덮어쓰지 않게.
#
# addon_version 을 적지 않으면 클러스터 버전의 기본 버전이 설치되고, 뒤에 기본 버전이 바뀌어도 plan 이 흔들리지 않는다
# (2026-10-27 기본: vpc-cni v1.22.4, coredns v1.13.2, kube-proxy v1.35.3, pod-identity-agent v1.4.1, metrics-server v0.9.0).
# 올리고 싶을 때 addon_version 을 명시한다. EBS CSI 는 없다(PVC 를 쓰지 않는다. 모델은 emptyDir, 사진은 S3).
# ---------------------------------------------------------------------------

# < 네트워크 3종 > 이미 있는 자체 관리 버전을 관리형으로 전환.
resource "aws_eks_addon" "vpc_cni" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "vpc-cni"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "PRESERVE"
  # 자격 증명은 노드 역할의 AmazonEKS_CNI_Policy (nodes.tf). Pod Identity 로 분리하는 것은 이후 과제.
}

resource "aws_eks_addon" "kube_proxy" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "kube-proxy"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "PRESERVE"
}

# CoreDNS 는 Deployment(2 replica)라 노드가 있어야 Running 이 된다. 노드 그룹 뒤에.
resource "aws_eks_addon" "coredns" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "coredns"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "PRESERVE"

  depends_on = [aws_eks_node_group.main]
}

# < Pod Identity Agent > DaemonSet. 노드마다 떠서 Pod 의 AWS SDK 요청을 받아 연결된 역할의 임시 자격 증명을 돌려준다.
# 이것이 있어야 aws_eks_pod_identity_association(iam.tf 등)이 동작한다.
resource "aws_eks_addon" "pod_identity_agent" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "eks-pod-identity-agent"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "PRESERVE"

  depends_on = [aws_eks_node_group.main]
}

# < metrics-server > kubectl top nodes/pods. 측정(2.1절)에서 Pod 의 CPU·메모리를 볼 때.
resource "aws_eks_addon" "metrics_server" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "metrics-server"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "PRESERVE"

  depends_on = [aws_eks_node_group.main]
}
