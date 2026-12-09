variable "name_prefix" {
  description = "이 환경의 이름 접두어(pg-dev, pg-prod). ALB 이름도 이 값이다(config 리포 ingress 의 load-balancer-name 과 계약)."
  type        = string
}

variable "zone_id" {
  description = "shared 의 Route 53 Hosted Zone ID."
  type        = string
}

variable "app_fqdn" {
  description = "이 환경의 서비스 호스트 이름 전체(data 모듈의 app_fqdn 과 같은 값. ACM 인증서 이름과 일치해야 한다)."
  type        = string
}