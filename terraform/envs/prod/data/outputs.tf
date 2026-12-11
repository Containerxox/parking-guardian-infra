# 다음 폴더(cluster, platform, dns-record)와 config 리포 config.env 생성이 읽는 값.

output "photos_bucket_name" {
  value = module.data.photos_bucket_name
}

output "models_bucket_name" {
  value = module.data.models_bucket_name
}

output "photos_bucket_arn" {
  value = module.data.photos_bucket_arn
}

output "models_bucket_arn" {
  value = module.data.models_bucket_arn
}

output "secret_names" {
  value = module.data.secret_names
}

output "secret_arns" {
  value = module.data.secret_arns
}

output "db_host" {
  value = module.data.db_host
}

output "db_port" {
  value = module.data.db_port
}

output "db_name" {
  value = module.data.db_name
}

output "db_master_secret_arn" {
  value = module.data.db_master_secret_arn
}

output "app_fqdn" {
  value = module.data.app_fqdn
}

output "acm_certificate_arn" {
  value = module.data.acm_certificate_arn
}

output "judgement_queue_url" {
  value = module.data.judgement_queue_url
}

output "judgement_dlq_url" {
  value = module.data.judgement_dlq_url
}

output "judgement_queue_arn" {
  value = module.data.judgement_queue_arn
}

output "judgement_dlq_arn" {
  value = module.data.judgement_dlq_arn
}

output "alb_logs_bucket_name" {
  value = module.data.alb_logs_bucket_name
}

output "alb_name" {
  value = module.data.alb_name
}

output "loki_bucket_name" {
  value = module.data.loki_bucket_name
}

output "loki_bucket_arn" {
  value = module.data.loki_bucket_arn
}
