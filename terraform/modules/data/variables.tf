variable "aws_region" {
  description = "리전. 장비와 관리자가 모두 한국이므로 서울."
  type        = string
}

variable "name_prefix" {
  description = "이 환경의 리소스 이름 접두어. 예: pg-dev, pg-prod. S3 버킷 이름은 뒤에 계정 ID 가 붙는다(코드가 실행 신원에서 읽음)."
  type        = string
}

# ---------------------------------------------------------------------------
# Budgets (architecture.md 4.1, 결정 12)
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# ECR (architecture.md 4.7)
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# Secrets Manager (architecture.md 4.8)
# ---------------------------------------------------------------------------
variable "secret_recovery_window_days" {
  description = "비밀 삭제 뒤 복구 가능 기간(일). 7~30, 또는 0(즉시 삭제, 복구 불가). 실습 반복을 위해 최소값."
  type        = number

  validation {
    condition     = var.secret_recovery_window_days == 0 || (var.secret_recovery_window_days >= 7 && var.secret_recovery_window_days <= 30)
    error_message = "secret_recovery_window_days 는 0 또는 7~30 이어야 한다."
  }
}

# ---------------------------------------------------------------------------
# network 스택에서 받는 값 (architecture.md 6.4 표: data ← network).
# 기본값이 없다. terraform.tfvars 에 적는다(ID 는 Git 에 올리지 않음). 값은 network 스택의 terraform output 에서:
#   terraform -chdir=../network output -json private_db_subnet_ids
#   terraform -chdir=../network output -raw  rds_security_group_id
# terraform_remote_state 로 직접 읽지 않는 이유: data 스택이 network 의 State 버킷 읽기 권한에 묶이고,
# 어느 값을 받는지가 코드에 드러나지 않는다. 변수로 받으면 입력이 명시적이고 스택 사이 결합이 느슨하다.
# ---------------------------------------------------------------------------
variable "private_db_subnet_ids" {
  description = "network 출력 private_db_subnet_ids. RDS 서브넷 그룹. AZ 가 다른 Subnet 2개 이상."
  type        = list(string)

  validation {
    condition     = length(var.private_db_subnet_ids) >= 2
    error_message = "RDS 서브넷 그룹은 AZ 가 다른 Subnet 이 2개 이상 필요하다."
  }
}

variable "rds_security_group_id" {
  description = "network 출력 rds_security_group_id. RDS 인스턴스에 붙는 SG(node 에서 5432 만 허용)."
  type        = string
}

# ---------------------------------------------------------------------------
# RDS 인스턴스 (architecture.md 4.5)
# ---------------------------------------------------------------------------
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

# ---------------------------------------------------------------------------
# dns: Route 53 영역 + ACM (architecture.md 4.9)
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# cicd: GitHub Actions → ECR 푸시용 OIDC 인증 (설계 범위 밖이었으나 2026-10-27 추가)
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# Phase 2 판별 큐 / inbox (ADR 0019)
# ---------------------------------------------------------------------------
variable "judgement_visibility_timeout_seconds" {
  description = "본 큐 가시성 제한(초). Worker 리스(55초)보다 길어야 한다."
  type        = number

  validation {
    condition     = var.judgement_visibility_timeout_seconds > 55
    error_message = "가시성 제한은 Worker 리스 55초보다 길어야 한다."
  }
}

variable "judgement_max_receive_count" {
  description = "본 큐에서 이 횟수만큼 받고도 지우지 못하면 DLQ 로 이동."
  type        = number
}

variable "judgement_retention_days" {
  description = "본 큐와 DLQ 의 메시지 보존 기간(일). ADR 0019 결정: 4일. FIFO 최대 14일."
  type        = number

  validation {
    condition     = var.judgement_retention_days >= 1 && var.judgement_retention_days <= 14
    error_message = "SQS 보존 기간은 1~14일."
  }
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

variable "app_fqdn" {
  description = "이 환경의 서비스 호스트 이름 전체. 예: dev.pg.example.com(dev), pg.example.com(prod). ACM 인증서 하나가 이 이름만 덮는다."
  type        = string

  validation {
    condition     = can(regex("^([a-z0-9-]+[.])+[a-z]{2,}$", var.app_fqdn))
    error_message = "app_fqdn 은 소문자 도메인 형식(dev.pg.example.com)이어야 한다. 끝에 점이나 https:// 를 붙이지 않는다."
  }
}

variable "zone_id" {
  description = "shared 의 Route 53 Hosted Zone ID. ACM 이 도메인 주인임을 확인하는 CNAME 레코드를 이 영역에 만든다."
  type        = string
}

variable "db_engine_version" {
  description = "PostgreSQL 엔진 버전(주 버전 숫자. 예: 16). 파라미터 그룹 계열(postgres<주 버전>)도 이 값에서 정해진다. 바꾸면 RDS 를 업그레이드하거나 다시 만든다."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+([.][0-9]+)?$", var.db_engine_version))
    error_message = "db_engine_version 은 숫자 형식이어야 한다(예: 16)."
  }
}

variable "db_backup_window" {
  description = "RDS 자동 백업 시간대(UTC, 형식 HH:MM-HH:MM). 서비스 이용이 적은 시간으로 정한다."
  type        = string

  validation {
    condition     = can(regex("^[0-2][0-9]:[0-5][0-9]-[0-2][0-9]:[0-5][0-9]$", var.db_backup_window))
    error_message = "db_backup_window 는 HH:MM-HH:MM 형식이어야 한다."
  }
}

variable "db_maintenance_window" {
  description = "RDS 정기 점검 시간대(UTC, 형식 Ddd:HH:MM-Ddd:HH:MM). 백업 시간대와 겹치지 않아야 한다."
  type        = string

  validation {
    condition     = can(regex("^(Mon|Tue|Wed|Thu|Fri|Sat|Sun):[0-2][0-9]:[0-5][0-9]-(Mon|Tue|Wed|Thu|Fri|Sat|Sun):[0-2][0-9]:[0-5][0-9]$", var.db_maintenance_window))
    error_message = "db_maintenance_window 는 Ddd:HH:MM-Ddd:HH:MM 형식이어야 한다."
  }
}

variable "judgement_dlq_visibility_timeout_seconds" {
  description = "DLQ(실패 보관함) 의 가시성 제한(초). 수동 재처리 때 메시지가 다시 보이기까지의 시간."
  type        = number

  validation {
    condition     = var.judgement_dlq_visibility_timeout_seconds >= 0 && var.judgement_dlq_visibility_timeout_seconds <= 43200
    error_message = "SQS 가시성 제한은 0~43200초."
  }
}

variable "alb_logs_retention_days" {
  description = "ALB 접근 로그 보관 일수. 지나면 자동 삭제해 저장 비용이 쌓이지 않게 한다."
  type        = number

  validation {
    condition     = var.alb_logs_retention_days >= 1
    error_message = "alb_logs_retention_days 는 1 이상."
  }
}
variable "loki_chunk_expire_days" {
  description = "Loki 청크 객체(pg/ prefix)의 S3 Lifecycle 만료 일수. Loki compactor 보존 기간 + 삭제 지연(2시간)보다 길어야 하는 비용 상한 안전망이다."
  type        = number

  validation {
    condition     = var.loki_chunk_expire_days >= 8
    error_message = "loki_chunk_expire_days 는 Loki 보존 기간(dev 7일)보다 길어야 한다(8 이상)."
  }
}
