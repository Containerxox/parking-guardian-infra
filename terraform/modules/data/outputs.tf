# 다음 스택과 config 리포가 받아 쓰는 값 (architecture.md 6.4 표, 6.2 계약표).

# --- storage: S3 ---
output "photos_bucket_name" {
  description = "위반 사진 버킷 이름. config 리포 config.env 의 S3_BUCKET."
  value       = aws_s3_bucket.this["photos"].bucket
}

output "models_bucket_name" {
  description = "모델 버킷 이름. config 리포 initContainer 의 sync 원본, `aws s3 sync` 대상."
  value       = aws_s3_bucket.this["models"].bucket
}

output "photos_bucket_arn" {
  description = "cluster 모듈 backend Pod Identity 정책(violations/* Put/Get/Head)."
  value       = aws_s3_bucket.this["photos"].arn
}

output "models_bucket_arn" {
  description = "cluster 모듈 backend Pod Identity 정책(v*/ Get/List)."
  value       = aws_s3_bucket.this["models"].arn
}

# --- storage: ECR ---
# 형식 <계정ID>.dkr.ecr.<리전>.amazonaws.com/parking-guardian/<이름>. docker tag/push 대상이고 config.env 의 이미지 주소.
# --- secrets ---
output "secret_names" {
  description = "Secrets Manager 비밀 이름. 키 app / seed. config 리포 externalsecret.yaml 과 put-secret-value 의 --secret-id."
  value       = { for k, s in aws_secretsmanager_secret.this : k => s.name }
}

output "secret_arns" {
  description = "비밀 ARN. platform 모듈 ESO Pod Identity 정책(Get/Describe). RDS 비밀 ARN 은 rds 단계에서 따로 출력."
  value       = { for k, s in aws_secretsmanager_secret.this : k => s.arn }
}

# --- rds ---
# config 리포 config.env → ConfigMap: DB_HOST, DB_PORT, DB_NAME. 비밀번호는 아래 ARN 의 비밀에서 ESO 가 가져온다.
output "db_host" {
  description = "RDS 엔드포인트 호스트. config.env 의 DB_HOST."
  value       = aws_db_instance.this.address
}

output "db_port" {
  description = "RDS 포트. config.env 의 DB_PORT."
  value       = aws_db_instance.this.port
}

output "db_name" {
  description = "데이터베이스 이름. config.env 의 DB_NAME."
  value       = aws_db_instance.this.db_name
}

output "db_master_secret_arn" {
  description = "RDS 관리형 마스터 비밀의 ARN(키 username, password). platform 모듈 ESO 정책, config 리포 externalsecret.yaml."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}

# --- dns ---
output "app_fqdn" {
  description = "이 환경의 서비스 호스트 이름. config 리포 Ingress host, CORS_ORIGINS, dns-record 레코드 이름."
  value       = var.app_fqdn
}

output "acm_certificate_arn" {
  description = "검증 완료된 ACM 인증서 ARN. config 리포 ingress.yaml 의 certificate-arn 어노테이션."
  value       = aws_acm_certificate_validation.app.certificate_arn
}


# --- ALB 이름 (Ingress 가 이 이름을 쓴다) ---
output "alb_name" {
  description = "ALB 이름. config 리포 Ingress 의 load-balancer-name 어노테이션과 dns-record 모듈의 ALB 조회 이름이 같아야 한다(= name_prefix)."
  value       = var.name_prefix
}
