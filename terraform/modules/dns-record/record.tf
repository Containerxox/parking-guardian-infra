# ---------------------------------------------------------------------------
# 서비스 주소 레코드: app_fqdn(예: dev.pg.example.com) → ALB.
# ALB 는 Terraform 이 만들지 않는다. config 리포의 Ingress 를 AWS Load Balancer Controller 가 읽어 만든다.
# 그래서 ALB 가 생긴 "뒤"에 이 모듈을 apply 하고, ALB 를 지우기 "전"에 이 모듈을 먼저 destroy 한다(조회 실패 방지).
# ALB 이름은 name_prefix 와 같다(config 리포 ingress 의 alb.ingress.kubernetes.io/load-balancer-name 이 환경별로 이 값이어야 한다).
# Alias 레코드: 요금 없이 AWS 리소스를 가리키는 Route 53 전용 A 레코드. Hosted Zone 꼭대기 이름(prod 의 pg.<도메인>)에도 쓸 수 있다.
# ---------------------------------------------------------------------------
data "aws_lb" "alb" {
  name = var.name_prefix
}

resource "aws_route53_record" "app" {
  zone_id = var.zone_id
  name    = var.app_fqdn
  type    = "A"

  alias {
    name                   = data.aws_lb.alb.dns_name
    zone_id                = data.aws_lb.alb.zone_id
    evaluate_target_health = true # ALB 의 타깃이 모두 unhealthy 면 레코드를 응답하지 않는다(장애 시 빈 응답. 레코드 하나라 실질 효과는 작다)
  }
}
