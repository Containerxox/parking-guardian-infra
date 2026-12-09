# ---------------------------------------------------------------------------
# Route 53 Hosted Zone: 하위 도메인 한 개(예: pg.example.com)의 DNS 안내표.
#
# 왜 shared 인가: Zone 을 새로 만들면 네임서버(NS) 4개가 새로 정해진다. 그 NS 를 도메인 등록 업체(가비아)에
#   등록해 두었으므로 Zone 이 바뀌면 인터넷에서 이 이름이 끊긴다. 환경(dev, prod)을 지우고 다시 만들어도 Zone 은 남아야 한다.
#   그래서 가장 오래 사는 이 스택에 두고 prevent_destroy 로 실수 삭제를 막는다.
#
# 왜 하위 도메인인가: 도메인 전체(example.com)를 이 Zone 으로 넘기면 그 도메인의 다른 이름(다른 서비스, 메일 등)도
#   모두 이 Zone 이 책임져야 한다. 하위 도메인(pg.example.com)만 위임하면 나머지는 그대로다.
#   가비아에는 이름 "pg" 의 NS 레코드 4개만 추가한다(출력 name_servers 의 값). 이 작업은 사용자가 직접 한다.
#
# 이 Zone 에 들어가는 레코드: ACM 검증 CNAME(data 모듈이 환경마다 만듦), 서비스 주소 A 레코드(dns-record 모듈).
#   dev = dev.<zone_name>, prod = <zone_name> 자체.
# 비용: 월 $0.50 (Hosted Zone 1개) + 쿼리 요금(미미).
# ---------------------------------------------------------------------------
resource "aws_route53_zone" "this" {
  name    = var.zone_name
  comment = "Parking Guardian delegated subdomain. Registrar must have NS records for this name pointing here."

  tags = {
    Name = var.zone_name
  }

  lifecycle {
    prevent_destroy = true
  }
}
