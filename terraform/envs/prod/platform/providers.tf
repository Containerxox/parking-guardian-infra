# 자격 증명·프로필은 코드에 없다. AWS CLI 와 같은 기본 체인을 쓰고 프로필은 AWS_PROFILE 환경변수로 고른다(README "인증").
# 실행 전 항상 `aws sts get-caller-identity` 로 계정과 사용자를 확인한다.
provider "aws" {
  region = var.aws_region

  # 이 폴더의 모든 리소스에 자동으로 붙는 공통 태그. 비용을 환경별로 나눠 보고, 정리할 대상을 찾는 데 쓴다.
  # Environment 와 Stack 은 폴더 이름과 같은 고정값이다(환경 분리).
  default_tags {
    tags = {
      Project     = var.project_name
      Environment = "prod"
      ManagedBy   = "terraform"
      Stack       = "platform"
    }
  }
}

# helm provider: 어느 클러스터에 어떻게 접속해 차트를 설치할지. 클러스터 정보는 같은 환경의 cluster 폴더 출력에서 읽는다.
# 인증: 고정 토큰을 State 에 두지 않고 apply 때마다 `aws eks get-token` 을 실행해 15분짜리 토큰을 받는다(exec).
# 이 토큰은 지금 Terraform 을 실행하는 신분(IAM 사용자)으로 만들어지므로 그 사용자가 cluster 의 관리자 목록에 있어야 한다.
data "aws_eks_cluster" "this" {
  name = data.terraform_remote_state.cluster.outputs.cluster_name
}

provider "helm" {
  kubernetes = {
    host                   = data.aws_eks_cluster.this.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.this.certificate_authority[0].data)

    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", data.terraform_remote_state.cluster.outputs.cluster_name, "--region", var.aws_region]
    }
  }
}
