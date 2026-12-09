variable "aws_region" {
  description = "리전. 장비와 관리자가 모두 한국이므로 서울."
  type        = string
}

variable "project_name" {
  description = "프로젝트 이름. Project 태그와 State 버킷 이름(<project_name>-tfstate-<계정 ID>)에 쓴다. bootstrap 의 project_name 과 같아야 한다."
  type        = string
}

variable "alb_controller_chart_version" {
  description = <<-EOT
    Helm 차트 eks/aws-load-balancer-controller 의 버전. 차트 버전 = 컨트롤러(appVersion) 버전과 같다(차트 버전 앞에 v 를 붙이면 컨트롤러 버전).
    옆의 alb-controller-iam-policy.json 은 이 버전의 공식 정책이다. 버전을 올리면 정책 파일도 같은 태그에서 다시 받는다:
      https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/v<버전>/docs/install/iam_policy.json
  EOT
  type        = string
}

variable "eso_chart_version" {
  description = "Helm 차트 external-secrets/external-secrets 버전(= 앱 버전). config 리포의 ExternalSecret 은 API external-secrets.io/v1 을 쓴다(ESO 1.x 이상)."
  type        = string
}

variable "argocd_chart_version" {
  description = "Helm 차트 argo/argo-cd 버전. 차트 버전과 Argo CD 앱 버전은 번호가 다르다. 값은 argocd-values.yaml."
  type        = string
}

variable "helm_timeout_seconds" {
  description = "Helm 차트 설치가 끝나기를 기다리는 최대 시간(초). 노드 준비가 늦으면 늘린다."
  type        = number
}
