variable "aws_region" {
  description = "리전. 장비와 관리자가 모두 한국이므로 서울."
  type        = string
}

variable "project_name" {
  description = "프로젝트 이름. Project 태그와 State 버킷 이름(<project_name>-tfstate-<계정 ID>)에 쓴다. bootstrap 의 project_name 과 같아야 한다."
  type        = string
}
