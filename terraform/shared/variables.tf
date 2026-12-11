variable "aws_region" {
  description = "리전. 장비와 관리자가 모두 한국이므로 서울."
  type        = string
}

variable "project_name" {
  description = "Project 태그 값과 ECR 저장소 이름의 접두어(ECR: <project_name>/backend)."
  type        = string
}

# --- Budget -----------------------------------------------------------------
variable "monthly_budget_usd" {
  description = "계정 월 예산(USD). 결정: 월 $20. Free plan 크레딧이 있어도 사용량 기준으로 경보를 받는다(크레딧 제외 집계)."
  type        = number
}

variable "budget_alert_percentages" {
  description = "경보를 보낼 예산 대비 실제 누적 비용의 비율(%). 결정: 50, 80, 100. 각 값마다 알림 1개."
  type        = list(number)

  validation {
    condition     = length(var.budget_alert_percentages) > 0 && alltrue([for p in var.budget_alert_percentages : p > 0 && p <= 1000])
    error_message = "budget_alert_percentages 는 0 보다 큰 비율(%) 목록이어야 한다."
  }
}

variable "budget_alert_emails" {
  description = "경보를 받을 이메일. 개인 정보라 기본값이 없고 terraform.tfvars(Git 제외)에만 적는다."
  type        = list(string)

  validation {
    condition     = length(var.budget_alert_emails) > 0
    error_message = "budget_alert_emails 에 최소 1개 이메일이 필요하다(terraform.tfvars 에 적는다)."
  }
}

# --- ECR --------------------------------------------------------------------
variable "ecr_repositories" {
  description = <<-EOT
    만들 ECR 저장소 이름 목록. 이 목록에 더하면 저장소, 수명 주기 정책, 출력, CI 역할 권한이 같이 따라온다.
    최종 목록은 backend / frontend / inference-worker 셋이다(CI 가 만드는 이미지. inference-worker 는 R6-4 부터 ONNX Worker).
    R6 비교용이던 inference-worker-onnx 는 R6-4 에서 채택하지 않기로 했으므로 목록에서 뺀다(실제 값은 terraform.tfvars).
    삭제 순서: 새 CI 로 inference-worker 의 ONNX 이미지 배포를 검증 → inference-worker-onnx 저장소를 비운다 → tfvars 에서 이름을 뺀다 → plan(destroy 1) 확인 → apply.
  EOT
  type        = list(string)
}

variable "ecr_keep_images" {
  description = <<-EOT
    저장소마다 유지할 "태그 있는 이미지" 수. 넘으면 오래된 것부터 지운다.
    주의: dev 가 새 이미지를 10개 넘게 올리는 동안 prod 가 옛 이미지를 쓰고 있으면 그 이미지가 지워질 수 있다(승격 방식).
    Stage 6 에서 prod 에 배포한 이미지를 보호하는 방법(예: prod 용 태그 접두어 규칙)을 정한다.
  EOT
  type        = number
}

# --- Route 53 ---------------------------------------------------------------
variable "zone_name" {
  description = <<-EOT
    위임받을 하위 도메인 영역 이름(예: pg.example.com). 결정: 도메인 전체가 아니라 이 하위 도메인만 가비아에서 위임한다.
    dev 는 dev.<zone_name>, prod 는 <zone_name> 자체를 서비스 주소로 쓴다. 실제 값은 terraform.tfvars 에만.
  EOT
  type        = string

  validation {
    condition     = can(regex("^([a-z0-9-]+[.])+[a-z]{2,}$", var.zone_name)) && length(split(".", var.zone_name)) >= 3
    error_message = "zone_name 은 하위 도메인(예: pg.example.com, 점이 2개 이상)이어야 한다. 도메인 전체(example.com)를 넣지 않는다."
  }
}

# --- GitHub Actions ---------------------------------------------------------
variable "github_repository" {
  description = "이미지를 빌드·푸시하는 앱 저장소(owner/repo). 신뢰 정책의 sub 조건에 들어가 다른 저장소의 워크플로는 이 역할을 쓸 수 없다. 기본값 없음(tfvars)."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository 는 owner/repo 형식이어야 한다."
  }
}

variable "github_repository_id" {
  description = "앱 저장소의 숫자 ID(저장소 설정이 아니라 GitHub API 의 id 값. 공개 저장소면 https://api.github.com/repos/<owner>/<repo> 의 첫 id). 이름은 바뀔 수 있지만 ID 는 불변이라 신뢰 정책의 저장소 조건에 쓴다."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.github_repository_id))
    error_message = "github_repository_id 는 숫자 문자열이어야 한다."
  }
}

variable "github_dev_branch" {
  description = "dev 역할(ECR 푸시)을 쓸 수 있는 브랜치. GitHub Environment dev 이고(AND) 이 브랜치에서 시작된 작업만 허용한다. 브랜치 이름만 적는다(refs/heads/ 없이)."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9._/-]+$", var.github_dev_branch)) && !startswith(var.github_dev_branch, "refs/")
    error_message = "github_dev_branch 는 브랜치 이름만 적는다(refs/heads/ 를 붙이지 않는다)."
  }
}

variable "github_prod_branch" {
  description = "prod 역할(ECR 읽기 전용)을 쓸 수 있는 브랜치. GitHub Environment prod 이고(AND) 이 브랜치에서 시작된 작업만 허용한다. 브랜치 이름만 적는다. dev 와 달라야 한다."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9._/-]+$", var.github_prod_branch)) && !startswith(var.github_prod_branch, "refs/")
    error_message = "github_prod_branch 는 브랜치 이름만 적는다(refs/heads/ 를 붙이지 않는다)."
  }

  validation {
    condition     = var.github_prod_branch != var.github_dev_branch
    error_message = "dev 와 prod 브랜치는 서로 달라야 한다(같으면 환경 분리가 의미 없다)."
  }
}

variable "ecr_untagged_expire_days" {
  description = "태그 없는(untagged) 이미지를 보관하는 일수. 지나면 수명 주기 정책이 삭제한다."
  type        = number

  validation {
    condition     = var.ecr_untagged_expire_days >= 1
    error_message = "ecr_untagged_expire_days 는 1 이상."
  }
}