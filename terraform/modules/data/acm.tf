# ---------------------------------------------------------------------------
# ACM 인증서: 이 환경의 서비스 호스트(app_fqdn) 하나. ALB 의 HTTPS(443)가 쓴다. 무료, 자동 갱신.
# 도메인 주인임을 "DNS 레코드(CNAME)"로 증명한다(DNS 검증). 레코드는 shared 의 Hosted Zone 에 만든다.
# 하위 도메인 위임(pg.<도메인>)이 가비아에 등록되어 인터넷에서 이 영역이 조회되어야 검증이 끝난다(NS 전파 후).
# ---------------------------------------------------------------------------
resource "aws_acm_certificate" "app" {
  domain_name       = var.app_fqdn # 한 이름만. 와일드카드 없음
  validation_method = "DNS"        # 이메일 검증은 수동이라 쓰지 않는다

  lifecycle {
    create_before_destroy = true
  }

  tags = {
    Name = var.app_fqdn
  }
}

# 인증서는 이름 하나(app_fqdn)만 덮으므로 확인용 레코드도 하나다. 반복 대상(for_each 의 키)을 "우리가 이미 아는 값"(app_fqdn)으로 두고,
# ACM 이 apply 때 돌려주는 레코드 이름·값은 속성 자리에만 넣는다. 반복 키를 ACM 이 돌려주는 값에서 뽑으면 plan 단계에서
# "키를 알 수 없다"는 오류가 날 수 있어서다.
resource "aws_route53_record" "acm_validation" {
  for_each = toset([var.app_fqdn])

  zone_id         = var.zone_id
  name            = one([for d in aws_acm_certificate.app.domain_validation_options : d.resource_record_name if d.domain_name == each.value])
  type            = one([for d in aws_acm_certificate.app.domain_validation_options : d.resource_record_type if d.domain_name == each.value])
  records         = [one([for d in aws_acm_certificate.app.domain_validation_options : d.resource_record_value if d.domain_name == each.value])]
  ttl             = 60
  allow_overwrite = true # 재발급으로 값이 바뀌면 덮어쓴다
}

# 검증이 끝날 때까지 기다린다. NS 위임이 안 되어 있으면 여기서 오래(최대 약 75분) 기다리다 실패한다.
resource "aws_acm_certificate_validation" "app" {
  certificate_arn         = aws_acm_certificate.app.arn
  validation_record_fqdns = [for r in aws_route53_record.acm_validation : r.fqdn]
}
