# parking-guardian-infra

Parking Guardian 의 AWS 인프라를 Terraform 으로 구축하는 레포지토리입니다. 콘솔에서 수동으로 만든 리소스 없이, VPC 부터 EKS, RDS, S3, SQS, 도메인과 인증서까지 코드로 만듭니다. **개발(dev)과 운영(prod)을 같은 설계도(모듈)로, State(상태 파일)는 따로** 만들 수 있게 구성되어 있습니다.

이 레포에는 **Terraform 코드만** 있습니다. 설계 문서(`docs/`), 변수 값(`*.tfvars`), backend 설정(`terraform/backend.hcl`), State, 실행 로그와 plan 파일은 Git 에 올리지 않습니다. 계정 ID, 도메인, ARN, 공인 IP 같은 실제 값도 올리지 않습니다(`scripts/check-static.py` 가 검사합니다).

> **상태(2026-12-09, Stage 4-A)**: 코드 재구성과 정적 검증까지 끝났습니다. **새 AWS 계정에는 아직 아무것도 만들지 않았습니다.** 기존 계정의 리소스, State, IAM, GitHub OIDC 설정은 재사용하지 않으며, 이 레포의 코드는 어떤 계정의 값도 포함하지 않습니다. 신규 계정의 Free plan 자격·크레딧·EKS/NAT 사용 가능 여부는 **리소스를 만들기 전에** 확인해야 합니다([사전 확인](#사전-확인-리소스를-만들기-전에)).

## 목차

- [프로젝트에서의 역할](#프로젝트에서의-역할)
- [폴더 구조](#폴더-구조)
- [묶음(스택) 구성과 수명](#묶음스택-구성과-수명)
- [dev 와 prod 의 차이](#dev-와-prod-의-차이)
- [주요 설계 결정](#주요-설계-결정)
- [비용 구조](#비용-구조)
- [사전 확인 (리소스를 만들기 전에)](#사전-확인-리소스를-만들기-전에)
- [인증](#인증)
- [구축 순서](#구축-순서)
- [검증](#검증)
- [삭제 순서: 남기는 것과 지우는 것](#삭제-순서-남기는-것과-지우는-것)
- [운영 시 주의 사항](#운영-시-주의-사항)
- [관련 레포지토리](#관련-레포지토리)

## 프로젝트에서의 역할

Parking Guardian 은 장애인 전용 주차구역의 불법주차를 AI 로 판정하는 Multi-Tenant 서비스입니다. 세 개의 레포지토리가 역할을 나눕니다.

| 레포지토리 | 담당 |
|---|---|
| App | 애플리케이션 코드, 컨테이너 이미지 빌드(CI) |
| **Infra (이 레포)** | AWS 리소스와 클러스터 기반 도구(Terraform) |
| Config | Kubernetes 매니페스트, Argo CD 배포 설정 |

이 레포는 클러스터 **안에 올라가는 애플리케이션**(Deployment, Service 등)은 다루지 않습니다. 그것은 Config 레포의 몫입니다. 이 레포가 클러스터 안에 직접 설치하는 것은 Helm 으로 올리는 기반 도구(AWS Load Balancer Controller, External Secrets Operator, Argo CD)뿐입니다.

## 폴더 구조

```
terraform/
  bootstrap/        계정당 1회. State 를 보관할 S3 버킷만 만든다. 이 폴더만 State 를 내 PC 에 둔다(닭과 달걀)
  shared/           계정 공통(수명 가장 김): GitHub OIDC 와 CI 역할(dev용·prod용), ECR 저장소, Route 53 Hosted Zone, Budget
  modules/          공통 설계도. dev 와 prod 가 같은 모듈을 쓰고 값만 다르게 넣는다
    network/  data/  cluster/  platform/  dns-record/
  envs/
    dev/   network/ data/ cluster/ platform/ dns-record/     폴더 하나 = 환경 하나의 State 하나(얇은 호출 파일)
    prod/  network/ data/ cluster/ platform/ dns-record/
scripts/            check-static.py(AWS 없이 정적 검사), check-plan.py(plan 결과 검사), make-backend-hcl.py
```

- **폴더 이름이 곧 환경 이름**입니다. `envs/dev/cluster` 에서 실행하면 dev 의 cluster State 만 건드립니다.
- 모듈에는 backend(State 위치)와 provider 설정이 없습니다. 그것은 환경 폴더가 가집니다.
- State 위치는 `<State 버킷>/<환경>/<묶음>/terraform.tfstate` 로 환경별로 나뉩니다. 계정 공통은 `shared/terraform.tfstate`.

## 묶음(스택) 구성과 수명

| 순서 | 묶음 | 수명 | 만드는 것 |
|---|---|---|---|
| 1 | `bootstrap` | **영구** | State 저장 S3 버킷(버전 관리, 암호화, 퍼블릭 차단, HTTPS 전용, S3 네이티브 잠금) |
| 2 | `shared` | **영구** | GitHub OIDC Provider 와 역할 2개(dev: ECR 푸시, prod: ECR 읽기만), ECR 저장소(backend, frontend, inference-worker), Route 53 Hosted Zone(위임받는 하위 도메인), Budget(월 $20, 50·80·100% 알림) |
| 3 | `envs/<환경>/network` | 환경 단위(비용 0) | VPC, 서브넷 6개, AZ 별 Private App 경로표, S3 Gateway Endpoint, 보안 그룹(ALB, 노드, RDS) |
| 4 | `envs/<환경>/data` | 환경 단위 | RDS, S3(photos, models, ALB 로그), SQS FIFO 판정 큐와 DLQ, Secrets Manager(빈 컨테이너), ACM 인증서(환경 호스트) |
| 5 | `envs/<환경>/cluster` | **쓸 때만 켠다**(비용 큼) | NAT Gateway, EKS, 노드 그룹, 관리형 Add-on, 클러스터 관리자 access entry, 워크로드 IAM 역할(Pod Identity) |
| 6 | `envs/<환경>/platform` | 쓸 때만 켠다 | Helm 으로 AWS Load Balancer Controller, External Secrets Operator, Argo CD 와 각 IAM 역할 |
| 7 | `envs/<환경>/dns-record` | 가장 나중 | ALB 가 만들어진 뒤 서비스 주소 Route 53 Alias 레코드 |

의존 관계: `bootstrap → shared → network → data → cluster → platform → (Config 레포 적용으로 ALB 생성) → dns-record`.
스택 사이의 값은 사람이 복사하지 않고 `terraform_remote_state` 로 **읽기 전용**으로 읽습니다. 그래서 앞 단계가 먼저 apply 되어 있어야 다음 단계의 `plan` 이 됩니다.

## dev 와 prod 의 차이

같은 모듈에 값만 다르게 넣습니다(차이는 각 `envs/<환경>/*/terraform.tfvars` 의 값에 있습니다. 코드의 `variables.tf` 에는 값이 없습니다).

| 항목 | dev | prod | 이유 |
|---|---|---|---|
| 이름 접두어 | `pg-dev` | `pg-prod` | 한 계정에 공존해도 이름이 겹치지 않는다 |
| VPC 대역 (`vpc_cidr`) | 환경마다 다른 /16 | 환경마다 다른 /16 | 나중에 두 VPC 를 이어도 겹치지 않는다 |
| NAT Gateway (`nat_gateway_mode`) | `single`: 첫 AZ 에 1개 | `per_az`: AZ 마다 1개, 각 AZ 경로표는 같은 AZ 의 NAT 만 사용 | 결정 R-001. 단일 NAT 는 그 AZ 가 장애일 때 다른 AZ 의 외부 통신도 끊긴다. dev 는 비용 우선 |
| RDS | Single-AZ, 삭제 보호 꺼짐, 백업 1일 | **Multi-AZ**, 삭제 보호 켜짐, 백업 7일(Free plan 제한 확인 후 조정) | 비용(Multi-AZ 는 약 2배) 대 가용성 |
| 서비스 주소 | `dev.<위임 영역>` | `<위임 영역>` 자체 | 하위 도메인 한 개를 위임받아 환경별 이름을 나눈다 |
| 노드 | min 0 / desired 2 / max 3 | min 2 / desired 2 / max 4 | 2 AZ 에 걸치도록 prod 는 최소 2 |
| 태그 | `Project, Environment=dev, ManagedBy, Stack` | `Environment=prod` | 환경별 비용 집계, 정리 대상 식별 |

> "Pod 를 여러 AZ 에 퍼뜨렸다"고 전체 시스템이 고가용성이 되는 것은 아닙니다. prod 의 RDS Multi-AZ 와 AZ 별 NAT 는 단일 AZ 장애에 대한 대비이지만, 그 밖의 단일 장애점(예: 단일 리전, 단일 계정, Argo CD 단일 인스턴스)은 남아 있습니다.

## 주요 설계 결정

| 결정 | 이유 |
|---|---|
| 환경별 폴더 + 공통 모듈 | 환경이 눈에 보이고 잘못된 환경에 적용하는 사고를 줄인다. 대안: tfvars 로 환경 전환(변수 파일을 잘못 고르는 사고), workspace(한 폴더·한 backend 에 환경이 섞임) |
| 스택 분리와 State 분리 | 수명이 다른 것을 나눈다. 비용이 큰 `cluster`, `platform` 만 껐다 켠다 |
| `shared` 묶음 | Route 53 Zone(NS 가 바뀌면 DNS 가 끊김), OIDC Provider(계정당 1개), ECR(dev 에서 검증한 이미지를 prod 가 그대로 씀), Budget(계정 단위)은 환경과 수명이 다르다 |
| 하위 도메인 위임 | 도메인 전체의 NS 를 바꾸면 그 도메인의 다른 이름까지 영향을 받는다. 하위 도메인(예: `pg.<도메인>`)만 위임하면 나머지는 그대로다 |
| NAT 경로를 `cluster` 가 추가 | NAT 를 지워도 `network` 의 경로표가 영향받지 않도록 경로는 별도 `aws_route` 로 `cluster` 가 소유한다. 경로표는 AZ 마다 하나 |
| Pod Identity 와 OIDC | Access Key 를 코드, 설정, GitHub Secrets 에 두지 않는다. 서비스마다 필요한 권한만 가진 역할을 따로 둔다 |
| 클러스터 관리자 명시(access entry) | "클러스터 만든 사람에게만 자동으로 관리자" 방식을 쓰지 않는다. 누가 관리자인지가 코드에 남는다. 관리자는 **IAM 사용자 이름**으로 지정하고(비우면 지금 실행하는 IAM 사용자가 자동 선택), Terraform·kubectl 을 실행하는 사용자가 포함되어야 한다 |
| `terraform_remote_state` 는 읽기만 | 복사 실수 제거. 환경 폴더의 key 는 코드에 고정되어 다른 환경 State 를 읽지 못하고 `scripts/check-static.py` 가 검사한다. **IAM 으로 환경별 State 접근을 나누지는 않는다**([자격 증명과 보안 영향](#자격-증명과-보안-영향)) |
| 비밀 값은 Terraform 밖 | Secrets Manager 는 빈 컨테이너만 만들고 값은 CLI 로 넣는다. RDS 마스터 비밀번호는 RDS 관리형이다 |
| ALB 접속 IP 제한 | `alb_ingress_cidrs` 는 모든 변수가 그렇듯 기본값이 없고, 모듈이 빈 목록·`0.0.0.0/0` 을 거부한다. 빠뜨린 채 apply 해서 전체 공개되는 사고를 막는다 |
| 노드 수 | min/desired/max 변수. desired 는 CLI 로 바꿔도 Terraform 이 되돌리지 않는다(`ignore_changes`). Karpenter 는 Stage 8 |
| Phase 1 잔재 제거 | `inference` ECR·역할·정책, `Phase` 태그, 구 계정 값 모두 없다(과거 코드는 Git 태그 `phase1-final`, `phase2-final` 로 보존) |

## 비용 구조

EKS 컨트롤 플레인, 노드, NAT Gateway 가 비용의 대부분이라 `cluster` 와 `platform` 은 쓸 때만 켭니다. 금액은 서울 리전 시간당 **대략값(추정)** 이며 신규 계정에서 AWS Pricing 으로 다시 확인합니다.

| 리소스 | 시간당 | 비고 |
|---|---|---|
| EKS 컨트롤 플레인 | 약 $0.10 | |
| 노드(`node_instance_type`) | 타입에 따라 다름(예상 단가는 PREP 문서 참고) | 신규 계정에서 허용되는 타입을 확인한 뒤 확정 |
| NAT Gateway | 약 $0.059 + 처리량 + EIP | dev 1개, **prod 는 AZ 수만큼** |
| RDS(`db_instance_class`) | 소액 | prod Multi-AZ 는 약 2배. `stop-db-instance` 로 정지 가능(7일 뒤 자동 재시작) |
| Route 53 Hosted Zone | 월 $0.50 | 영구 |
| Secrets Manager | 비밀당 월 $0.40 | |

이전 실행 기록으로는 dev 전체 가동이 시간당 약 $0.6 수준이었습니다(신규 계정에서 재산정 필요).
Budget 은 **월 $20**, 예산의 **50% / 80% / 100%** 실제 비용에서 이메일을 보냅니다(자동 조치 없음). 크레딧은 제외하고 집계합니다.

## 사전 확인 (리소스를 만들기 전에)

아래는 **읽기 전용 확인**이며 비용이 없습니다. 하나라도 막히면 apply 하지 않고 대안을 정합니다.

1. 루트 MFA 켜짐, 루트 Access Key 없음.
2. 기존 IAM 사용자와 CLI 프로필 `parking-guardian` 을 그대로 씁니다(별도 Terraform 실행 역할을 만들지 않습니다). 콘솔 로그인용 MFA 와 Access Key 관리는 [자격 증명과 보안 영향](#자격-증명과-보안-영향)을 읽고 정합니다. **AWS Organizations 를 만들지 않습니다**(Free plan 이 자동으로 유료 플랜이 될 수 있음).
3. 플랜과 크레딧: `aws freetier get-account-plan-state` 와 콘솔의 Credits 페이지(공식 문서마다 크레딧 만료가 6개월/12개월/184일로 달라 콘솔이 기준).
4. **EKS 와 NAT Gateway 를 이 계정이 쓸 수 있는지**, 노드 인스턴스 타입 제한(구 Free 계정에는 허용 타입 제한이 있었다), RDS 백업 보관 일수 상한(구 계정은 1일), KMS 사용 가능 여부(구 계정은 SCP 로 거부).
5. 서비스 한도: EC2 On-Demand vCPU, EIP, VPC, NAT.
6. Budget 알림 이메일 주소 준비(`terraform.tfvars` 에만).
7. 가비아에서 위임할 하위 도메인 이름 결정(예: `pg`)과 도메인의 현재 DNS 레코드 확인.

## 인증

- Terraform 1.10 이상(S3 backend 의 `use_lockfile` 사용, DynamoDB 잠금 테이블 없음), AWS CLI v2.
- **기존 IAM 사용자와 CLI 프로필 `parking-guardian` 하나만** 씁니다(리전 `ap-northeast-2`). `shared`, dev, prod 모두 같은 프로필입니다. 역할 맡기(AssumeRole)와 역할별 프로필은 쓰지 않습니다.
- 코드의 provider 블록에는 `access_key`, `secret_key`, `profile` 을 적지 않습니다. 프로필은 실행하는 창의 환경변수로만 고릅니다.

```powershell
$env:AWS_PROFILE = "parking-guardian"
aws sts get-caller-identity     # Account 가 이 프로젝트의 새 계정이고, Arn 이 이 프로젝트의 IAM 사용자(.../user/...)인지 확인
```

| 하는 일 | 프로필 |
|---|---|
| `bootstrap`, `shared` | `parking-guardian` |
| `envs/dev/*`, dev 의 kubectl | `parking-guardian` |
| `envs/prod/*`, prod 의 kubectl | `parking-guardian` |

**모든 `terraform` 명령 전에 신원을 확인합니다.** 구 계정에서도 같은 프로필 이름을 썼으므로, Account 가 새 계정인지 반드시 봅니다. 이 저장소는 AWS 에 접속하는 확인 명령을 자동으로 실행하지 않습니다(사용자가 직접 실행). 환경(dev, prod)을 구분해 주는 것은 프로필이 아니라 **작업 폴더와 State 경로**입니다(`envs/dev/…` 에서 실행하면 dev State 만 다룹니다).

### 변수 파일(`terraform.tfvars`)과 자동 전달되는 값

**원칙: 값은 한곳(폴더마다 `terraform.tfvars`)에, 코드에는 값이 없다.**

| 파일 | 담는 것 | Git |
|---|---|---|
| `variables.tf` | 변수 이름, 설명, 타입, 검증만. **`default` 가 없다**(`check-static.py` 가 검사) | 올림 |
| `terraform.tfvars` | 그 폴더의 실제 설정값 전부(리전, 인스턴스 사양, 노드 수, 저장소 크기, CIDR, AZ, 버전, 보존 기간 등) | **제외** |
| `terraform.tfvars.example` | 입력할 값에 대한 설명만(값 없음, 전부 주석) | 올림 |
| `backend.hcl` | State 버킷 위치(계정 ID 포함) | **제외** (예제만 올림) |
| `modules/*` | 변수를 직접 정하지 않고 환경 폴더(`envs/*/*`)가 `var.*` 로 넘겨준 값만 사용 | 올림 |
| `envs/<환경>/*/main.tf` | 모듈 호출과 `terraform_remote_state` 연결. 환경 이름·State 경로 같은 고정값 | 올림 |

값을 바꾸려면 해당 폴더의 `terraform.tfvars` 만 고치고 `terraform plan` 으로 변경 내용을 먼저 확인합니다. `terraform.tfvars` 를 처음 만들 때는 같은 폴더의 `.example` 에 적힌 변수 설명을 보고 모든 변수를 채웁니다(빠뜨리면 Terraform 이 값을 물어봅니다).

**변수로 열지 않고 코드에 고정한 값과 이유**

| 고정 값 | 이유 |
|---|---|
| 환경 폴더의 State key(`dev/network/…`), `local.env`, `name_prefix` | 환경 분리. 변수가 되면 tfvars 오타 하나로 dev 폴더가 prod State 를 읽거나 쓴다 |
| 모듈 사이 참조(서브넷 ID, 보안그룹, ARN 등) | 값이 아니라 연결이다. `terraform_remote_state`·모듈 출력으로 자동 전달한다 |
| Pod Identity 연결 이름(네임스페이스, ServiceAccount 이름) | Config 저장소 매니페스트와 맞춰야 하는 약속이다. 한쪽만 바꾸면 Pod 가 AWS 권한을 못 받는다(`modules/cluster/contracts.tf`) |
| ECR 태그 변경 불가, GitHub OIDC 의 Environment·ref·저장소 ID AND 조건, 암호화·공개 차단, IAM 최소 권한 | 보안 규칙. 변수가 되면 설정 실수로 약해질 수 있다 |
| prod 설계 규칙(AZ 별 NAT, RDS Multi-AZ, 삭제 보호) | 값은 tfvars 에 있지만 `envs/prod/*/guards.tf` 가 어긋나면 plan 을 중단시킨다 |
| 리소스 구조(서브넷 분할 규칙, 규칙 개수, 정책 구문) | 값이 아니라 설계다. 바꾸려면 코드 리뷰를 거친다 |

- **사람이 제공해야 하는 값**: `shared` 의 `zone_name`(위임받을 하위 도메인), `github_repository`, `budget_alert_emails`, `network` 의 `alb_ingress_cidrs`(접속을 허용할 공인 IP/32), `cluster` 의 `eks_public_access_cidrs`(kubectl·Terraform 접속 IP/32).
- **자동으로 전달되는 값**: State 버킷 이름(`<project_name>-tfstate-<계정 ID>` 를 실행 신원에서 계산), 앞 단계의 출력(서브넷, 보안그룹, 버킷·큐 ARN, 비밀 ARN, 클러스터 이름, Zone ID, 서비스 주소)은 `terraform_remote_state` 로 읽어 옵니다.
- **클러스터 관리자(`admin_user_names`)**: 비워 두면 **지금 Terraform 을 실행하는 IAM 사용자**(`aws sts get-caller-identity` 의 `user/<이름>`)가 자동으로 관리자가 됩니다(계정 ID 는 자동, 사용자 경로는 뺌). 다른 IAM 사용자도 넣으려면 이름(ARN 아님)을 적습니다. 루트 계정으로 실행하면 자동 선택이 안 되고 관리자 목록이 비어 plan 이 중단되므로 이름을 직접 적습니다.
- State 저장 설정은 `terraform/backend.hcl`(Git 제외)에 있고, bootstrap 직후 `terraform output -raw backend_hcl` 로 만들거나 `python scripts/make-backend-hcl.py --account-id <12자리> --project-name <프로젝트 이름> --region <리전>` 로 만듭니다. 각 폴더의 State 경로(key)는 `versions.tf` 에 고정되어 있습니다.

## GitHub Actions OIDC 신뢰 정책과 GitHub 설정

`shared` 의 CI 역할 2개는 장기 Access Key 없이 GitHub 의 일회용 토큰(OIDC)으로 임시 자격 증명을 받습니다. 신뢰 정책은 **아래 4개 조건을 모두 만족해야(AND)** 통과합니다.

| 조건 키 | dev 역할 | prod 역할 | 역할 |
|---|---|---|---|
| `aud` | `sts.amazonaws.com` | 같음 | 토큰의 대상이 AWS STS 인가 |
| `sub` | `…:environment:dev` | `…:environment:prod` | 어느 저장소의 어느 GitHub Environment 인가(구·신 형식 모두) |
| `ref` | `refs/heads/<dev 브랜치>` | `refs/heads/<prod 브랜치>` | 어느 브랜치에서 시작됐는가. Environment 를 쓰는 작업의 `sub` 에는 브랜치가 없어서 별도 조건으로 막는다 |
| `repository_id` | 저장소 숫자 ID | 같음 | 저장소 이름이 바뀌어도 변하지 않는 식별자 |

- 브랜치 이름은 `shared/terraform.tfvars` 의 `github_dev_branch`, `github_prod_branch`, 저장소 ID 는 `github_repository_id` 입니다(예제 파일에 설명).
- **Push 이벤트 제한은 IAM 이 아니라 워크플로**가 합니다. 앱 저장소 `.github/workflows/build-push.yml` 의 `on:` 이 `push`(develop)만 받고, `workflow_dispatch` 는 없습니다. IAM 조건 키 목록에서 이벤트 이름(`event_name`)은 확인되지 않아 쓰지 않습니다.
- 워크플로 파일 경로를 고정하는 조건과 `sub` 형식 커스터마이징은 쓰지 않기로 했습니다.
- main 에서 도는 이미지 빌드는 아직 없습니다. main 은 "dev 에서 검증된 같은 이미지를 prod 로 승격"하는 워크플로가 맡고, 그 구현(커밋 SHA 와 이미지 Digest 관리 포함)은 Stage 6 입니다. prod 역할은 ECR 읽기 전용입니다.
- AWS 문서가 이 조건 키들을 지원한다고 적어 두었지만(`aud`, `sub`, `ref`, `repository_id`, `environment` 등), 실제 토큰이 통과하는지는 dev 역할 apply 후 **실제 push 한 번으로 확인**합니다(조건 키를 잘못 쓰면 오류 없이 항상 거부될 수 있습니다).

**GitHub 에서 직접 설정할 것** (저장소 Settings 화면. Terraform 이나 이 저장소의 스크립트가 하지 않습니다)

1. **Environments → New environment**: `dev`, `prod` 두 개를 만듭니다(이름은 소문자 그대로. 신뢰 정책의 `environment:dev|prod` 와 같아야 합니다).
2. **배포 브랜치 제한**: 각 Environment 설정의 *Deployment branches and tags* 에서 *Selected branches and tags* 를 고르고 `dev` Environment 는 `develop`, `prod` Environment 는 `main` 만 추가합니다. 다른 브랜치의 작업은 그 Environment 를 쓰는 잡이 시작되지 않습니다(IAM 과 별도로 한 번 더 막는 장치).
3. **Environment variable**: 각 Environment 의 *Environment variables* 에 `AWS_ROLE_ARN` 을 넣습니다. dev 에는 `shared` 출력의 dev 역할 ARN 을, prod 에는 prod 역할 ARN 을 넣습니다(역할 ARN 은 `shared` apply 후에 생깁니다). 예전의 *Repository variable* `AWS_ROLE_ARN` 이 있으면 지웁니다(Environment 변수가 가려지지만 혼동을 막기 위해).
4. **브랜치 보호**(권장): `develop`, `main` 에 force push 금지와 삭제 금지를 켭니다. 워크플로 파일을 고쳐 푸시하는 것이 곧 `on:` 제한을 푸는 길이기 때문입니다. 개인 프로젝트라 필수 리뷰까지 요구할지는 선택입니다.
5. **prod Environment 보호 규칙**(선택): *Required reviewers* 를 켜면 prod 역할을 쓰는 잡이 승인을 받아야 시작합니다(Stage 6 승격 워크플로에서 유용).
6. 앱 저장소의 Secret `CONFIG_REPO_TOKEN`(Config 저장소 쓰기용 PAT)은 이 변경과 무관하며 그대로 둡니다.

## 자격 증명과 보안 영향

이 프로젝트는 Terraform 실행용 별도 IAM 역할(MFA 로 맡는 임시 자격 증명)과 역할별 State 접근 제한을 **쓰지 않기로 했습니다.** 기존 IAM 사용자 하나의 Access Key(프로필 `parking-guardian`)로 모든 폴더를 실행합니다. 그 결과 달라지는 점:

| 항목 | 역할 방식(채택 안 함) | 지금(IAM 사용자 하나) | 영향 |
|---|---|---|---|
| 키가 유출되면 | MFA 없이는 역할을 맡지 못하고 사용자 자체 권한은 "역할 맡기"뿐 | **그 키가 가진 권한이 그대로 노출**(관리자급이면 계정 전체). 키는 만료되지 않는다 | 가장 큰 차이. 키 관리가 곧 계정 보안이다 |
| 자격 증명 수명 | 임시(최대 1시간) | 장기 키(직접 폐기·교체하기 전까지 유효) | 노트북 분실·백업·화면 공유·실수로 올린 파일의 위험이 오래 지속된다 |
| MFA | API 호출 단계에서 강제 가능 | 키로 호출하는 CLI/Terraform 에는 MFA 가 적용되지 않는다(콘솔 로그인에만 MFA 가능) | 키만 있으면 MFA 와 무관하게 호출 가능 |
| 환경별 State 접근 | dev 역할은 prod State 접근을 IAM 으로 거부 | 같은 사용자라 **IAM 으로는 dev 와 prod 를 구분하지 않는다** | dev 폴더에서 prod State 를 읽거나 쓰는 것이 권한상 가능하다 |
| 실수로 prod 를 건드릴 위험 | 역할을 잘못 고르면 권한 오류로 막힘 | 막는 장치는 **코드와 습관**뿐 | 아래 "남아 있는 보호 장치" |
| 감사 기록(CloudTrail) | 역할 세션 이름으로 구분 | 모두 같은 사용자 이름으로 기록 | 누가·어느 환경 작업인지 구분이 어렵다 |
| 설정 복잡도 | MFA 코드 입력, 환경변수 내보내기 | 프로필 하나 | 쉽고 실수할 일이 줄어든다 |

**남아 있는 보호 장치(코드 수준, 권한 수준이 아님)**
- 환경 폴더의 backend key 와 `terraform_remote_state` key 는 코드에 고정되어 있어, `envs/dev/*` 코드가 prod State 를 읽도록 쓰여 있지 않습니다. `scripts/check-static.py` 가 폴더 이름, key, `env`, 이름 접두어, 태그, 다른 환경 이름 혼입을 검사합니다.
- 환경마다 State 파일이 다르고 이름·VPC 대역·태그가 달라 한 폴더의 apply 가 다른 환경 리소스를 바꾸지 않습니다. 단 **같은 키로는 어느 폴더에서든 prod 폴더로 이동해 apply 할 수 있습니다.** apply 전에 현재 폴더와 계정을 확인하는 것이 유일한 방어선입니다.
- prod 는 이 프로젝트의 계획 단계에서 `validate`, 가능한 범위의 plan 까지만 합니다(apply 하지 않음).
- State 버킷은 퍼블릭 차단, 버전 관리, 암호화, HTTPS 전용입니다.

**권장하는 보완책(필수 아님, 비용 0)**
1. 콘솔 로그인에 MFA 를 켜고, 루트 계정 MFA 를 켭니다.
2. Access Key 는 `~/.aws/credentials` 에만 두고(클라우드 동기화 폴더·Git·스크린샷 금지), 90일마다 새 키로 교체한 뒤 옛 키를 비활성화·삭제합니다. IAM 콘솔의 "마지막 사용" 정보로 안 쓰는 키를 찾습니다.
3. 사용자 권한은 Terraform 이 필요로 하는 만큼으로 유지하되, 관리자급이라면 그 사실을 인지하고 Budget 알림(월 $20, 50/80/100%)을 이상 사용 탐지 수단으로 씁니다.
4. 나중에 필요하면 IAM Identity Center(SSO)나 역할 방식으로 되돌릴 수 있습니다. 코드는 역할에 의존하지 않으므로(클러스터 관리자 목록은 사용자 이름 기반이며 ARN 직접 지정도 가능) 바꿔도 구조를 다시 짤 필요가 없습니다.
5. 진짜 환경 격리가 필요해지면 계정을 나누는 것이 정답입니다(비용과 Free plan 제한으로 이번에는 한 계정).

변하지 않은 것: **EKS Pod Identity(서비스별 IAM 역할)와 GitHub OIDC(CI 역할 dev/prod)는 그대로**입니다. 이것들은 "Terraform 을 실행하는 사람"의 자격 증명이 아니라 앱과 CI 가 쓰는 역할입니다.

## 구축 순서

각 폴더는 `plan` 으로 변경 내용을 확인한 뒤 `apply` 합니다. 완료 기준은 apply 직후 다시 `plan` 했을 때 `No changes.` 가 나오는 것입니다. 변수 파일은 폴더의 `terraform.tfvars.example` 을 복사해 값을 채웁니다(`terraform.tfvars` 는 Git 에 올라가지 않음). **apply 는 비용이 발생할 수 있으므로 항상 사람이 확인하고 실행합니다.**

### 1. bootstrap (프로필 `parking-guardian`)

```powershell
cd terraform\bootstrap
terraform init
terraform plan
terraform apply
terraform output -raw backend_hcl | Out-File -Encoding ascii ..\backend.hcl     # 이후 모든 폴더가 공유하는 backend 설정(Git 제외)
```

Git Bash 에서는 `terraform output -raw backend_hcl > ../backend.hcl`. 형식은 `terraform/backend.hcl.example`. 이후 폴더는 다음처럼 초기화합니다: `shared` 는 `terraform init -backend-config=..\backend.hcl`, 환경 폴더는 `terraform init -backend-config=..\..\..\backend.hcl`.
bootstrap 의 `terraform.tfstate`(로컬)는 **잃어버리면 안 됩니다**(Git 에는 없음). 안전한 곳에 백업하세요.

### 2. shared (프로필 `parking-guardian`)

```powershell
cd terraform\shared
copy terraform.tfvars.example terraform.tfvars   # zone_name(위임 하위 도메인), github_repository, budget_alert_emails 를 채운다
terraform init -backend-config=..\backend.hcl
terraform plan ; terraform apply
terraform output route53_name_servers
```

**DNS 위임(사용자 작업)**: 출력된 네임서버 4개를 도메인 등록 업체(가비아)에 **하위 도메인 이름(예: `pg`)의 NS 레코드**로 등록합니다. 도메인 전체의 NS 를 바꾸지 않습니다. 전파는 수 분~48시간이 걸릴 수 있고 `dig NS <하위 도메인>` 으로 확인합니다. 이 전에 `data` 를 apply 하면 ACM 인증서 검증이 끝나지 않습니다.

### 3. dev (프로필 `parking-guardian`, 작업 폴더 `envs/dev/…`) — network → data → cluster → platform → (Config 적용) → dns-record

```powershell
cd terraform\envs\dev\network
copy terraform.tfvars.example terraform.tfvars        # alb_ingress_cidrs
terraform init -backend-config=..\..\..\backend.hcl
terraform plan ; terraform apply
# data, cluster, platform, dns-record 도 같은 방식. State 버킷 이름과 앞 단계 출력은 자동으로 읽는다(terraform.tfvars 에 적지 않는다).
```

- `data` 후: Secrets Manager 비밀 값 주입(CLI, 값을 출력하지 않는다), 모델 업로드(`models` 버킷의 `v1-onnx/` 아래에 ONNX 모델 `default.onnx`, `last.onnx`. R6-4 부터 PyTorch `.pt`(`v1/`)는 쓰지 않는다). 모델 파일과 해시는 App 저장소 `benchmarks/onnx/manifest.json` 과 대조한다.
- `cluster` 전: 지금 Terraform 을 실행하는 IAM 사용자가 관리자 목록에 들어가는지 확인합니다(기본은 자동 선택. 루트 계정으로 실행하지 않았는지 확인). 비면 아무도 접속하지 못합니다.
- `platform` 후: Config 레포 적용(Argo CD)으로 ALB 가 만들어지면 `dns-record`.

### 4. prod (프로필 `parking-guardian`, 작업 폴더 `envs/prod/…`) — 이 단계에서는 apply 하지 않음

계획 단계에서 prod 는 `terraform validate` 와 가능한 범위의 `plan` 까지만 합니다. `cluster`·`platform` 의 `plan` 은 앞 단계 State 가 있어야 하므로 prod `network`·`data` 가 apply 되기 전에는 `validate` 만 가능합니다.

## 검증

AWS 계정 없이(비용 0):

```powershell
terraform fmt -check -recursive terraform                 # 서식
# 모든 폴더(bootstrap, shared, envs/*/*): validate
cd terraform\envs\dev\cluster ; terraform init -backend=false ; terraform validate
python scripts\check-static.py                            # 계정 값·default 금지·예제는 주석만·tfvars 값 유출·환경 폴더 일관성 검사(Git 추적 파일 대상)
python scripts\check-plan.py --self-test                  # plan 검사 스크립트 자체 시험
```

AWS 계정으로(plan 은 리소스를 바꾸지 않지만 **State 잠금은 유지**한다 — 다른 apply 가 진행 중일 때 어긋난 State 로 plan 하지 않게 `-lock=false` 를 쓰지 않는다):

```powershell
terraform plan -input=false -out=tfplan
terraform show -json tfplan > plan.json                   # plan.json 에는 계정 ID 가 있다: Git 제외(.gitignore)
python scripts\check-plan.py --env dev --stack cluster --plan plan.json
```

`validate` 와 정적 검사는 AWS 의 응답을 확인하지 않으므로 **실제 AWS 가 허용하는 설정인지(권한, 한도, Free plan 제한)는 확인하지 못합니다.** 그것은 [사전 확인](#사전-확인-리소스를-만들기-전에)과 실제 `plan`/`apply` 에서 확인합니다.

## 삭제 순서: 남기는 것과 지우는 것

| 구분 | 대상 | 평소에 | 비고 |
|---|---|---|---|
| **영구(공통, 남긴다)** | `bootstrap`(State 버킷) | 지우지 않는다 | `prevent_destroy`. 마지막에 지울 때는 버킷을 비운 뒤 |
| | `shared`(OIDC, 역할, ECR, Hosted Zone, Budget) | 지우지 않는다 | Zone 은 `prevent_destroy`: 지우면 NS 가 바뀌어 DNS 가 끊긴다. ECR 은 이미지가 남아 있으면 삭제 실패 |
| **환경 단위(유지 가능)** | `envs/<환경>/network`, `envs/<환경>/data` | 보통 유지 | 비용 거의 0(RDS 와 비밀 제외). 지울 때는 RDS 삭제 보호 해제, 최종 스냅샷, S3 버킷 비우기, 비밀 7일 유예가 먼저 |
| **환경 단위(지운다)** | `envs/<환경>/dns-record`, `platform`, `cluster` | **쓰지 않을 때 지운다** | 비용이 큰 것. 아래 순서 |

환경 하나를 내릴 때 순서(생성의 역순):

1. `dns-record` 를 **가장 먼저** 지웁니다(ALB 가 사라지면 조회가 실패합니다).
2. Config 레포의 Argo CD 앱을 지워 ALB 와 모니터링 볼륨이 사라진 것을 확인합니다. StatefulSet 이 만든 PVC 는 Argo CD 가 지우지 않으므로 수동 삭제가 필요합니다(EBS 볼륨이 남아 과금됩니다).
   **Karpenter 가 있으면 순서가 더 있습니다**: Karpenter 가 만든 EC2 는 Terraform 이 모릅니다(State 에 없음). `karpenter-config` 앱(NodePool)을 먼저 지워 `kubectl get nodeclaims` 와 `aws ec2 describe-instances`(태그 `karpenter.sh/nodepool`)가 0 이 된 것을 확인한 **뒤에** `karpenter` 앱을 지웁니다. 순서를 바꾸면 EC2 가 고아로 남아 과금이 계속되고, `cluster`/`network` destroy 가 서브넷·보안 그룹이 사용 중이라 실패합니다. 상세: Config 레포 `platform/karpenter-config/README.md`.
3. `platform`, `cluster` 순서로 `terraform destroy`.
4. `data`, `network` 는 보통 유지합니다. RDS 는 쓰지 않을 때 `aws rds stop-db-instance` 로 정지합니다(7일 뒤 자동 재시작).
5. 계정 전체를 정리할 때만 `shared`, `bootstrap` 을 마지막에 지웁니다.

확인: EKS, EC2, NAT, EIP, ALB, EBS 가 0 인지 AWS CLI(읽기 전용)로 조회하고, 남는 월 비용을 기록합니다.

## 운영 시 주의 사항

- **중단된 apply**: 노드 그룹처럼 오래 걸리는 생성을 Ctrl+C 로 끊으면 AWS 에는 리소스가 있고 State 에는 없을 수 있습니다. 순서는 ① Terraform 프로세스가 정말 없는지 확인 ② State 잠금 확인 ③ `plan` 으로 차이 확인 ④ 필요하면 `import`. `-target` 은 쓰지 않습니다.
- **State 잠금**: S3 네이티브 잠금(`use_lockfile`)을 씁니다. 같은 폴더를 동시에 실행하지 않습니다.
- **환경 혼동 방지**: 같은 IAM 사용자로 모든 환경을 실행하므로 IAM 이 실수를 막아 주지 않습니다. 실행 전 `aws sts get-caller-identity` 로 계정을 확인하고, **현재 폴더**(`envs/dev` 인지 `envs/prod` 인지)와 `terraform plan` 결과의 리소스 이름(`pg-dev-…` / `pg-prod-…`)을 확인합니다. `scripts/check-static.py` 는 환경 폴더의 이름·backend key·태그가 서로 맞는지 검사합니다.
- **RDS 최종 스냅샷 이름**: 환경 이름 + `-final` 로 고정입니다. 같은 이름의 스냅샷이 남아 있으면 다음 destroy 가 실패하므로 지운 뒤 다시 만들 때는 옛 스냅샷을 먼저 정리합니다.
- **ECR 수명 주기**: 저장소마다 태그 있는 이미지 10개만 유지합니다. dev 가 새 이미지를 많이 올리는 동안 prod 가 옛 이미지를 쓰고 있으면 그 이미지가 지워질 수 있으므로 승격 방식(Stage 6)에서 보호 규칙을 정합니다.
- **ALB 이름은 `pg-<환경>`**: Config 레포의 Ingress `load-balancer-name` 이 환경별로 이 값이어야 `dns-record` 가 ALB 를 찾습니다.
- **plan 확인 도구**: `scripts/check-plan.py` 는 plan 의 변경이 의도한 모양인지 확인합니다(apply 는 하지 않음).
- **실제 값 보호**: 계정 ID, 도메인, ARN, 공인 IP 는 `tfvars` 와 로컬 문서에만 두고 README, 커밋에 넣지 않습니다.

## 관련 레포지토리

| Repository | 설명 | GitHub |
|---|---|---|
| App | 애플리케이션 소스 코드 및 AI 추론 로직 | [Containerxox/Parking-guardian](https://github.com/Containerxox/Parking-guardian) |
| Infra | Terraform 기반 AWS 인프라 구축 및 관리 (이 레포) | [Containerxox/parking-guardian-infra](https://github.com/Containerxox/parking-guardian-infra) |
| Config | Kubernetes 매니페스트 및 Argo CD GitOps 배포 설정 | [Containerxox/Parking-guardian-config](https://github.com/Containerxox/Parking-guardian-config) |
