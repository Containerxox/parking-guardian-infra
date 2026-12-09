# 서비스 주소.

output "app_url" {
  value = module.dns_record.app_url
}

output "alb_dns_name" {
  value = module.dns_record.alb_dns_name
}
