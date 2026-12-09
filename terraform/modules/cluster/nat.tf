# ---------------------------------------------------------------------------
# NAT Gateway (architecture.md 4.2): Private App Subnet 의 노드·Pod 가 인터넷으로 "나가는" 길.
# 들어오는 연결은 받지 않는다(그건 Public Subnet 의 ALB 가 한다).
#
# 노드가 밖으로 나가야 하는 것: ECR API(이미지 매니페스트·인증. 레이어 본체는 S3 Endpoint), EKS API, STS, CloudWatch,
#   Helm 차트·컨테이너 레지스트리(ECR Public, GHCR 등), OS 패키지, 외부 알림 API.
#
# 왜 network 가 아니라 cluster 모듈인가: 시간당 약 $0.059 + 처리 GB 당 $0.059 로 비용이 붙는다.
#   클러스터가 없을 때 NAT 만 켜 둘 이유가 없으므로 클러스터와 같은 수명으로 묶는다.
#
# 몇 개를 둘까 (결정 R-001, 변수 nat_gateway_mode):
#   single : 첫 AZ 에 1개. 모든 AZ 의 경로표가 그 NAT 로 온다. dev. 그 AZ 가 장애면 다른 AZ 의 외부 통신도 끊긴다.
#   per_az : AZ 마다 1개, 각 AZ 의 경로표는 같은 AZ 의 NAT 로 간다. prod. 한 AZ 장애가 다른 AZ 로 번지지 않는다.
#   per_az 는 NAT 비용(시간당 약 $0.059 + EIP)이 AZ 수만큼 늘어난다.
# ---------------------------------------------------------------------------
locals {
  # keys() 는 문자열 순서로 돌려준다("a", "c"). single 은 첫 AZ 만 쓴다.
  all_azs = keys(var.public_subnet_ids_by_az)
  nat_azs = var.nat_gateway_mode == "per_az" ? local.all_azs : [local.all_azs[0]]
}

# < Elastic IP > NAT 의 고정 공인 IP. NAT 는 EIP 가 필수다.
# 이 IP 가 "노드·Pod 가 밖에 보일 때의 주소" 다. 외부 서비스 IP 허용 목록에 넣을 값은 이것.
# EIP 는 NAT 에 붙어 있는 동안 무료, 떼어 놓고 안 쓰면 시간당 $0.005.
resource "aws_eip" "nat" {
  for_each = toset(local.nat_azs)

  domain = "vpc"

  tags = {
    Name = "${var.name_prefix}-nat-${each.key}"
  }
}

# < NAT Gateway > 해당 AZ 의 Public Subnet 에 놓는다. 생성 1~2분.
resource "aws_nat_gateway" "this" {
  for_each = toset(local.nat_azs)

  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = var.public_subnet_ids_by_az[each.key]

  tags = {
    Name = "${var.name_prefix}-nat-${each.key}"
  }

  # Public Subnet 의 IGW 경로가 있어야 NAT 가 밖으로 나갈 수 있다. network 모듈이 이미 만들었으므로 명시적 의존은 없다.
}

# < Private App 경로표마다 기본 경로 추가 > 0.0.0.0/0 → NAT.
# 경로표는 network 모듈 소유다. network 가 route 를 inline 블록으로 쓰지 않았기 때문에
# 다른 State 인 여기서 aws_route 를 추가해도 network 의 다음 plan 이 "모르는 경로" 라며 지우지 않는다.
# destroy 하면 이 경로만 사라지고 Private App Subnet 은 다시 "인터넷 경로 없음" 으로 돌아간다(S3 Endpoint 경로는 그대로).
resource "aws_route" "private_app_nat" {
  for_each = var.private_app_route_table_ids

  route_table_id         = each.value
  destination_cidr_block = "0.0.0.0/0"
  # per_az: 같은 AZ 의 NAT. single: 모든 경로표가 첫 AZ 의 NAT.
  nat_gateway_id = aws_nat_gateway.this[var.nat_gateway_mode == "per_az" ? each.key : local.nat_azs[0]].id

  lifecycle {
    precondition {
      condition     = toset(keys(var.private_app_route_table_ids)) == toset(keys(var.public_subnet_ids_by_az))
      error_message = "Public Subnet 과 Private App 경로표의 AZ 목록이 같아야 한다(network 모듈의 출력을 그대로 넘긴다)."
    }
  }
}
