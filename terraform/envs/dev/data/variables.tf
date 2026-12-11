variable "aws_region" {
  description = "리전. 장비와 관리자가 모두 한국이므로 서울."
  type        = string
}

variable "project_name" {
  description = "프로젝트 이름. Project 태그와 State 버킷 이름(<project_name>-tfstate-<계정 ID>)에 쓴다. bootstrap 의 project_name 과 같아야 한다."
  type        = string
}

variable "secret_recovery_window_days" {
  description = "비밀 삭제 뒤 복구 가능 기간(일). 7~30, 또는 0(즉시 삭제, 복구 불가). 실습 반복을 위해 최소값."
  type        = number
}

variable "db_instance_class" {
  description = "인스턴스 클래스. t4g = Graviton(ARM) 버스터블. 부족하면 한 단계 큰 클래스로 올린다."
  type        = string
}

variable "db_allocated_storage_gb" {
  description = "gp3 저장소 크기(GB). gp3 최소 20."
  type        = number
}

variable "db_name" {
  description = "처음 만들 데이터베이스 이름. 앱 config.py 의 DB_NAME 기본값과 같다."
  type        = string
}

variable "db_master_username" {
  description = "마스터 사용자 이름. 비밀번호는 RDS 가 만들어 Secrets Manager 에 둔다. 앱 config.py 의 DB_USER 기본값과 같다."
  type        = string
}

variable "db_backup_retention_days" {
  description = <<-EOT
    자동 백업 보관 일수. 0 이면 백업 끔(Multi-AZ 는 백업이 필요해서 0 불가). 구 Free 플랜 계정에서는 상한이 1일이었다
    (CreateDBInstance 가 FreeTierRestrictionError 로 거부, 2026-10-27). 신규 계정의 실제 제한은 4-B(읽기 전용 확인)에서 확인한 뒤
    환경별 값을 정한다. 유료 플랜이면 prod 는 7 이상으로 올린다.
  EOT
  type        = number
}

variable "db_deletion_protection" {
  description = "true 면 콘솔·CLI·Terraform 어디서도 삭제가 거부된다. 지울 때는 먼저 false 로 apply."
  type        = bool
}

variable "judgement_visibility_timeout_seconds" {
  description = "본 큐 가시성 제한(초). Worker 리스(55초)보다 길어야 한다."
  type        = number
}

variable "judgement_max_receive_count" {
  description = "본 큐에서 이 횟수만큼 받고도 지우지 못하면 DLQ 로 이동."
  type        = number
}

variable "judgement_retention_days" {
  description = "본 큐와 DLQ 의 메시지 보존 기간(일). ADR 0019 결정: 4일. FIFO 최대 14일."
  type        = number
}

variable "inbox_retention_days" {
  description = "사진 버킷 inbox/ (판별용 임시 사진) 만료 일수. ADR 0019 결정 10: 7일."
  type        = number
}

variable "db_multi_az" {
  description = <<-EOT
    true 면 다른 AZ 에 대기 복제본을 두어 한 AZ 가 장애여도 자동 전환한다(prod). 비용은 약 2배.
    false 는 Single-AZ(dev). 기본값이 없다: 환경마다 의도해서 정한다.
  EOT
  type        = bool
}

variable "db_engine_version" {
  description = "PostgreSQL 엔진 버전(주 버전 숫자. 예: 16). 파라미터 그룹 계열(postgres<주 버전>)도 이 값에서 정해진다. 바꾸면 RDS 를 업그레이드하거나 다시 만든다."
  type        = string
}

variable "db_backup_window" {
  description = "RDS 자동 백업 시간대(UTC, 형식 HH:MM-HH:MM). 서비스 이용이 적은 시간으로 정한다."
  type        = string
}

variable "db_maintenance_window" {
  description = "RDS 정기 점검 시간대(UTC, 형식 Ddd:HH:MM-Ddd:HH:MM). 백업 시간대와 겹치지 않아야 한다."
  type        = string
}

variable "judgement_dlq_visibility_timeout_seconds" {
  description = "DLQ(실패 보관함) 의 가시성 제한(초). 수동 재처리 때 메시지가 다시 보이기까지의 시간."
  type        = number
}

variable "alb_logs_retention_days" {
  description = "ALB 접근 로그 보관 일수. 지나면 자동 삭제해 저장 비용이 쌓이지 않게 한다."
  type        = number
}

variable "loki_chunk_expire_days" {
  description = "Loki 청크(pg/ prefix) S3 Lifecycle 만료 일수(Loki 보존 7일(일반)/14일(warn·error)의 2배 이상). index/ 는 제외한다."
  type        = number
  default     = 30
}
