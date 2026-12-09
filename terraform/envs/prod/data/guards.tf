# prod 설계 규칙 보호: terraform.tfvars 를 잘못 고쳐도 prod 가 설계와 다른 구성으로 plan 되지 않게 막는다.
output "design_guard" {
  value = "ok"

  precondition {
    condition     = var.db_multi_az == true
    error_message = "prod 의 RDS 는 Multi-AZ 이다(결정 R-001). terraform.tfvars 의 db_multi_az 를 true 로 한다."
  }

  precondition {
    condition     = var.db_deletion_protection == true
    error_message = "prod 의 RDS 는 삭제 보호를 켠다. 지워야 할 때만 의도해서 끄고 apply 한 뒤 다시 켠다."
  }
}
