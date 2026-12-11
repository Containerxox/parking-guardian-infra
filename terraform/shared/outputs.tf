output "route53_zone_id" {
  description = "Hosted Zone ID. 환경 스택(data 의 ACM 검증 레코드, dns-record 의 서비스 주소 레코드)이 쓴다."
  value       = aws_route53_zone.this.zone_id
}

output "route53_zone_name" {
  description = "위임 영역 이름(하위 도메인). 환경별 서비스 주소의 기준."
  value       = aws_route53_zone.this.name
}

output "route53_name_servers" {
  description = "영역의 네임서버 4개. 도메인 등록 업체(가비아)에 \"하위 도메인 이름\"의 NS 레코드로 그대로 등록한다(도메인 전체 NS 를 바꾸지 않는다)."
  value       = aws_route53_zone.this.name_servers
}

output "ecr_repository_urls" {
  description = "ECR 저장소 URL(키: backend, frontend, inference-worker. R6 전환 기간에는 inference-worker-onnx 도 남아 있을 수 있다). 이미지 푸시, config 리포의 이미지 주소."
  value       = { for k, r in aws_ecr_repository.this : k => r.repository_url }
}

output "github_oidc_provider_arn" {
  description = "GitHub OIDC Provider ARN(참고)."
  value       = aws_iam_openid_connect_provider.github.arn
}

output "github_actions_role_arns" {
  description = "GitHub Actions 가 맡을 역할 ARN(키: dev, prod). 앱 저장소의 GitHub Environment 별 Variable AWS_ROLE_ARN 에 넣는다(비밀 아님)."
  value       = { for k, r in aws_iam_role.github_actions : k => r.arn }
}

output "budget_name" {
  description = "월 예산 이름."
  value       = aws_budgets_budget.monthly.name
}
