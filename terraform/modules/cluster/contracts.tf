# ---------------------------------------------------------------------------
# Config 저장소(쿠버네티스 매니페스트)와 이름이 같아야 하는 값 — 변수가 아니라 고정값으로 둔다.
#
# 왜 변수로 열지 않나: 이 이름들은 "인프라 설정"이 아니라 두 저장소 사이의 약속(계약)이다. 한쪽만 바꾸면
#   Pod 가 AWS 자격 증명을 받지 못해(S3·SQS 호출이 "Unable to locate credentials") 조용히 실패한다.
#   바꿔야 한다면 Config 저장소(serviceaccount-*.yaml, KEDA 설치)와 함께 코드로 바꾸고 리뷰를 거친다.
# Pod Identity 연결 = (클러스터, 네임스페이스, ServiceAccount 이름) ↔ IAM 역할.
# ---------------------------------------------------------------------------
locals {
  app_namespace             = "parking-guardian" # 앱 네임스페이스(Config: namespace.yaml)
  backend_service_account   = "backend"          # API (Config: serviceaccount-backend.yaml)
  worker_service_account    = "inference-worker" # 판정 Worker
  relay_service_account     = "relay"            # Outbox Relay
  keda_namespace            = "keda"             # KEDA 설치 네임스페이스
  keda_service_account      = "keda-operator"    # KEDA operator
  loki_namespace            = "monitoring"       # Loki 설치 네임스페이스(Config: argocd/envs/<환경>/apps/loki.yaml)
  loki_service_account      = "loki"             # Loki(차트 값 serviceAccount.name 으로 고정)
  karpenter_namespace       = "karpenter"        # Karpenter 설치 네임스페이스(Config: argocd/envs/<환경>/apps/karpenter.yaml)
  karpenter_service_account = "karpenter"        # Karpenter 컨트롤러(차트 값 serviceAccount.name 으로 고정)
}
