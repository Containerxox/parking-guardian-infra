# ---------------------------------------------------------------------------
# ECR 이미지 저장소 (컨테이너 이미지 창고). 기본 3개: <project>/backend, <project>/frontend, <project>/inference-worker.
#   backend  API 와 Outbox Relay 가 같은 이미지를 쓴다(명령만 다르다).
#   inference-worker   판별 Worker(ONNX Runtime, torch 없음. R6-4 에서 PyTorch 이미지를 ONNX 로 교체했다. 압축 약 190 MB).
#   Phase 1 의 inference 저장소는 만들지 않는다(과거 코드는 Git 태그 phase1-final 로 보존).
#   (R6 의 비교용 저장소 inference-worker-onnx 는 R6-4 에서 목록에서 뺀다: ONNX 를 채택해 inference-worker 로 통일했다. 코드에서는 제거했고,
#    실제 삭제는 새 CI 배포 검증 뒤 저장소를 비우고 terraform.tfvars 에서 이름을 빼서 한다. 상태에는 아직 남아 있을 수 있다.)
#   이 목록에 이름을 더하면 아래 저장소, 수명 주기 정책, 출력, GitHub Actions 역할 권한이 모두 자동으로 따라온다(같은 for_each).
#
# shared 에 두는 이유: dev 에서 검증한 "같은 이미지(같은 태그)"를 prod 가 그대로 쓰는 승격 방식을 위해 환경이 공유한다.
#   태그는 변경 불가(IMMUTABLE)라 "이 태그 = 그 커밋의 이미지" 가 항상 성립한다.
# 이미지는 CI(GitHub Actions)가 빌드해 올린다. Terraform 은 저장소만 만든다.
#
# 비용: 저장 $0.10/GB·월. 이미지 크기는 이전 측정(2026-10-30, 로컬 빌드)으로 api 압축 약 84 MB, worker 압축 약 660 MB(PyTorch 시절, R6-4 이후 약 190 MB). 저장소마다
# 태그 있는 이미지를 ecr_keep_images 개 유지하므로 worker 가 월 $0.7 안팎으로 가장 크다 [추정, 신규 계정에서 재확인].
# 전송: 노드가 이미지를 받을 때 ECR API 는 NAT 를 거치지만 레이어 본체는 S3 Gateway Endpoint 를 거친다(무료).
# 노드 역할의 Pull 권한은 계정의 모든 저장소 대상이다(cluster 모듈 nodes.tf).
#
# 저장소 이름의 "/" 는 네임스페이스처럼 보이게 하는 관례일 뿐이다.
# ---------------------------------------------------------------------------
locals {
  ecr_repositories = toset(var.ecr_repositories)
}

resource "aws_ecr_repository" "this" {
  # set 을 for_each 하면 each.key == each.value. 주소는 aws_ecr_repository.this["backend"].
  for_each = local.ecr_repositories

  name = "${var.project_name}/${each.key}"

  # IMMUTABLE: 같은 태그로 다시 푸시할 수 없다. "abc1234 태그 = 그 커밋의 이미지" 가 항상 성립해
  # 배포 매니페스트의 태그만 보고 무엇이 떠 있는지 알 수 있다. latest 처럼 움직이는 태그는 못 쓴다.
  image_tag_mutability = "IMMUTABLE"

  # 푸시할 때마다 OS 패키지 취약점을 기본 스캔(무료). 결과는 콘솔·describe-image-scan-findings.
  image_scanning_configuration {
    scan_on_push = true
  }

  # AES256 = SSE-S3 상당의 기본 암호화. KMS 는 쓰지 않는다 (결정 23).
  encryption_configuration {
    encryption_type = "AES256"
  }

  # force_delete 기본값 false: 이미지가 남아 있으면 destroy 가 실패한다. 삭제 전에 비운다(README).

  tags = {
    Name = "${var.project_name}/${each.key}"
  }
}

# < Lifecycle 정책 > 태그 있는 이미지 최근 10개만 유지. 그 이상은 오래된 것부터 삭제해 저장 비용을 막는다.
# 태그 없는(untagged) 이미지는 같은 태그를 다시 푸시할 수 없으므로(IMMUTABLE) 거의 생기지 않지만,
# 멀티 아키텍처 매니페스트의 조각 등으로 생길 수 있어 1일 뒤 삭제 규칙을 둔다.
# 정책은 JSON 이라 jsonencode 로 HCL 에서 만든다(따옴표·쉼표 실수 방지).
resource "aws_ecr_lifecycle_policy" "this" {
  for_each = aws_ecr_repository.this

  repository = each.value.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "untagged 이미지는 ${var.ecr_untagged_expire_days}일 뒤 삭제"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = var.ecr_untagged_expire_days
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "태그 있는 이미지 최근 ${var.ecr_keep_images}개 유지"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = var.ecr_keep_images
        }
        action = { type = "expire" }
      },
    ]
  })
}
