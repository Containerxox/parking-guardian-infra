# prod 설계 규칙 보호: terraform.tfvars 를 잘못 고쳐도 prod 가 설계와 다른 구성으로 plan 되지 않게 막는다.
# (값은 tfvars 에 있지만 "prod 는 이래야 한다"는 규칙은 코드에 남긴다. 규칙을 바꾸려면 설계 결정을 바꾸고 이 코드를 리뷰한다.)
output "design_guard" {
  value = "ok"

  precondition {
    condition     = var.nat_gateway_mode == "per_az"
    error_message = "prod 는 AZ 마다 NAT Gateway 를 둔다(결정 R-001). terraform.tfvars 의 nat_gateway_mode 를 per_az 로 한다."
  }
}
