# ---------------------------------------------------------------------------
# GitHub Actions → AWS 접속 (OIDC). 장기 Access Key 를 GitHub 에 저장하지 않는다.
#
# 동작: GitHub Actions 작업이 "이 요청은 저장소 X 의 환경/브랜치 Y 에서 왔다"는 일회용 증명서(OIDC 토큰)를 받아 AWS 에 내밀면,
#   AWS 가 아래 신뢰 정책(누구까지 허용하는가)을 확인하고 해당 IAM 역할의 임시 자격 증명(최대 1시간)을 준다.
#
# OIDC Provider 는 계정당 하나만 만들 수 있다 → shared 에 둔다. (구 계정의 Provider 와 무관하다. 새 계정에 새로 만든다.)
# 역할은 둘로 나눈다(GitHub 작업이 어느 환경에서 도는가에 따라 권한이 다르다):
#   dev  : ECR 에 이미지를 올린다(push). 신뢰: GitHub Environment "dev" 또는 develop 브랜치.
#   prod : ECR 에서 읽기만 한다(dev 에서 검증된 같은 이미지를 쓰므로 올릴 필요가 없다). 신뢰: GitHub Environment "prod" 만.
# 실제로 워크플로가 어떤 역할을 어떻게 쓰는지는 Stage 6 에서 확정한다. 여기서는 역할과 신뢰 조건의 틀을 만든다.
# ---------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"

  client_id_list = ["sts.amazonaws.com"]

  # thumbprint_list 는 적지 않는다. AWS 가 GitHub 의 서버 인증서를 신뢰하는 CA 목록으로 직접 검증한다.
  # (구 코드는 지문 2개를 하드코딩했다. 지문이 바뀌면 깨지는 설정이라 제거.) 이 provider 버전에서 필수가 아님은 validate 로 확인한다.

  tags = {
    Name = "github-actions"
  }
}

locals {
  github_owner = split("/", var.github_repository)[0]
  github_repo  = split("/", var.github_repository)[1]

  # GitHub 가 토큰에 넣는 "sub"(요청한 곳) 문자열의 두 가지 형식을 모두 허용한다.
  #   기본:  repo:<owner>/<repo>:environment:<이름>   또는   repo:<owner>/<repo>:ref:refs/heads/<브랜치>
  #   신형식: repo:<owner>@<id>/<repo>@<id>:...  (소유자·저장소 ID 가 붙는 형식. ID 는 모르므로 * 로 둔다)
  # 실제 토큰이 어느 형식으로 오는지는 Stage 6 에서 한 번 확인한다.
  dev_subjects = flatten([
    ["repo:${var.github_repository}:environment:dev", "repo:${local.github_owner}@*/${local.github_repo}@*:environment:dev"],
    [for b in var.github_dev_branches : "repo:${var.github_repository}:ref:refs/heads/${b}"],
    [for b in var.github_dev_branches : "repo:${local.github_owner}@*/${local.github_repo}@*:ref:refs/heads/${b}"],
  ])

  prod_subjects = [
    "repo:${var.github_repository}:environment:prod",
    "repo:${local.github_owner}@*/${local.github_repo}@*:environment:prod",
  ]
}

data "aws_iam_policy_document" "github_trust" {
  for_each = {
    dev  = local.dev_subjects
    prod = local.prod_subjects
  }

  statement {
    sid     = "GitHubOIDC"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = each.value
    }
  }
}

resource "aws_iam_role" "github_actions" {
  for_each = toset(["dev", "prod"])

  name                 = "${var.project_name}-gha-${each.key}"
  description          = "Assumed by GitHub Actions (${var.github_repository}) via OIDC. ${each.key == "dev" ? "Pushes images to ECR." : "Reads images from ECR only."}"
  assume_role_policy   = data.aws_iam_policy_document.github_trust[each.key].json
  max_session_duration = 3600 # 1시간. 빌드 하나에 충분

  tags = {
    Name = "${var.project_name}-gha-${each.key}"
  }
}

# < dev 권한 > 로그인 + 이미지 올리기. 대상은 이 계정의 ECR 저장소 목록뿐이다(다른 저장소·서비스 권한 없음).
data "aws_iam_policy_document" "github_dev" {
  statement {
    sid       = "EcrLogin"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"] # 이 동작은 리소스를 지정할 수 없어 * 가 필요하다
    resources = ["*"]
  }

  statement {
    sid    = "EcrPush"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage",
      "ecr:DescribeImages",
      "ecr:DescribeRepositories",
    ]
    resources = [for r in aws_ecr_repository.this : r.arn]
  }
}

# < prod 권한 > 로그인 + 읽기만. 이미지를 올리거나 지울 수 없다.
data "aws_iam_policy_document" "github_prod" {
  statement {
    sid       = "EcrLogin"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "EcrRead"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:DescribeImages",
      "ecr:DescribeRepositories",
    ]
    resources = [for r in aws_ecr_repository.this : r.arn]
  }
}

resource "aws_iam_role_policy" "github_actions" {
  for_each = {
    dev  = data.aws_iam_policy_document.github_dev.json
    prod = data.aws_iam_policy_document.github_prod.json
  }

  name   = "ecr-${each.key == "dev" ? "push" : "read"}"
  role   = aws_iam_role.github_actions[each.key].id
  policy = each.value
}
