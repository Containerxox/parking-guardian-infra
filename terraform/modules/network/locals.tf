# 서브넷 대역 계산. /16 VPC 안의 배치 (예: 10.X.0.0/16, AZ a·c):
#   Private App  /20  index 0, 1      10.X.0.0/20,  10.X.16.0/20    EKS 노드와 Pod (VPC CNI 가 Pod 마다 IP 를 써서 크게)
#   Public       /24  index 32, 33    10.X.32.0/24, 10.X.33.0/24    ALB 와 NAT Gateway 만
#   Private DB   /24  index 40, 41    10.X.40.0/24, 10.X.41.0/24    RDS 만
#   10.X.48.0 ~ 10.X.255.255 는 비워 둔다(이후 확장용).
# cidrsubnet(범위, 늘릴 비트 수, 번호): /16 + 4비트 = /20, /16 + 8비트 = /24.
locals {
  private_app_subnet_cidrs = { for i, az in var.azs : az => cidrsubnet(var.vpc_cidr, 4, i) }
  public_subnet_cidrs      = { for i, az in var.azs : az => cidrsubnet(var.vpc_cidr, 8, 32 + i) }
  private_db_subnet_cidrs  = { for i, az in var.azs : az => cidrsubnet(var.vpc_cidr, 8, 40 + i) }
}
