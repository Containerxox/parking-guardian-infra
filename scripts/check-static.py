#!/usr/bin/env python3
"""AWS 에 접속하지 않고 저장소 파일만 읽어 "하면 안 되는 것"이 없는지 검사한다. (Stage 4-A 정적 검증)

    python scripts/check-static.py            # 저장소 루트에서. 위반이 있으면 종료 코드 1

검사 항목
  1. 계정 식별값: 12자리 계정 ID, 계정 ID 가 든 ARN·ECR 주소, 실제 형식의 vpc-/subnet-/sg- ID(예시 값 123456789012, 000000000000 은 허용)
  2. 구 계정 잔재: 구 도메인·구 RDS 호스트 조각, Phase 태그(`Phase = "1"`), inference 리소스·변수·역할(주석 제외, 컴포넌트 이름 inference-worker, inference_worker 는 허용)
  3. 올리면 안 되는 파일: *.tfvars, backend.hcl, *.tfstate*, *.tfplan, plan JSON
  4. 환경 폴더 일관성(dev/prod 복사 실수 방지): 폴더 이름 = backend key 의 환경 = locals.env = name_prefix = default_tags 의 Environment,
     remote_state 의 key 는 자기 환경(<env>/…) 또는 shared 만 읽는다
  5. 모듈에 backend 와 provider 설정이 없다(환경 폴더가 가진다)
  6. *.tfvars.example 에는 실제처럼 보이는 값(IP, 이메일, 도메인, 계정 ID)이 없고 "<설명>" 자리표시만 있다
  7. 실제 terraform.tfvars(Git 제외)에 적힌 문자열 값이 Git 추적 파일 어디에도 들어 있지 않다(예제·문서·코드로의 유출 방지)
  8. 폐기한 "Terraform 실행용 IAM 역할·MFA 역할 프로필" 방식의 흔적이 없다(결정 2026-12-09: IAM 사용자 하나, 프로필 parking-guardian)
읽는 대상은 `git ls-files` 가 돌려주는 추적 파일이다.
"""
from __future__ import annotations

import hashlib
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
ALLOWED_ACCOUNT_IDS = {"123456789012", "000000000000"}
STACKS = ("network", "data", "cluster", "platform", "dns-record")

# 구 계정에서 나온 값(구 RDS 호스트의 식별 조각, 구 도메인의 이름 부분)의 SHA-256. 공개 저장소라 값 자체를 코드에 적지 않고 해시만 둔다.
# 줄을 영숫자·하이픈 덩어리(토큰)로 나눠 각 토큰의 해시를 비교한다.
OLD_TOKEN_SHA256 = {
    "a3672c6ea7307e2051508d31b7b9729415f0dd78425ee5e88349c5a4a4be4637",
    "f563b92b751c0014c61c2708c2754ff8cbc431d625b27e7364c68b4d737bbdc8",
}

# 쓰지 않기로 한 방식의 이름. 코드·문서·예제 어디에도 남아 있으면 안 된다(이 파일 자신은 제외).
RETIRED_TOKENS = ["github_dev_branches", "job_workflow_ref", "amazon-cloudwatch-observability", "cloudwatch_agent", "container_insights", "cloudwatch_addon_version", "pg-terraform", "pg-shared", "mfa_serial", "export-credentials", "admin_role_names", "iam-examples", "role_session_name"]

problems: list[str] = []


def fail(path: str, line: int | None, msg: str) -> None:
    problems.append(f"{path}{':' + str(line) if line else ''}: {msg}")


def tracked_files() -> list[str]:
    out = subprocess.run(["git", "-C", str(ROOT), "ls-files"], capture_output=True, text=True, encoding="utf-8", check=True).stdout
    return [f for f in out.splitlines() if f]


def is_text(path: pathlib.Path) -> bool:
    return path.suffix.lower() in {".tf", ".hcl", ".md", ".py", ".json", ".yaml", ".yml", ".example", ".txt", ".tftest"} or path.name in {".gitignore"} \
        or path.name.endswith(".tfvars.example") or path.name.endswith(".tftest.hcl")


def comment_free(line: str) -> str:
    """# 로 시작하는 줄과 줄 끝 주석을 지운다(문자열 안의 #은 드물어 무시)."""
    stripped = line.lstrip()
    if stripped.startswith("#") or stripped.startswith("//"):
        return ""
    return re.split(r"\s#", line, maxsplit=1)[0]


def check_text(rel: str, text: str) -> None:
    for n, line in enumerate(text.splitlines(), 1):
        for m in re.finditer(r"(?<![0-9A-Za-z])([0-9]{12})(?![0-9A-Za-z])", line):
            if m.group(1) not in ALLOWED_ACCOUNT_IDS:
                fail(rel, n, f"12자리 숫자(계정 ID 로 보임): {m.group(1)[:3]}…")
        for m in re.finditer(r"\b(vpc|subnet|sg|rtb|igw|nat|eni)-[0-9a-f]{17}\b", line):
            fail(rel, n, f"실제 형식의 AWS 리소스 ID: {m.group(0)[:8]}…")
        for retired in RETIRED_TOKENS:
            if retired in line:
                fail(rel, n, f"폐기한 방식의 흔적이 남아 있다: {retired}")
        for token in re.findall(r"[A-Za-z0-9-]{6,}", line):
            if hashlib.sha256(token.lower().encode()).hexdigest() in OLD_TOKEN_SHA256:
                fail(rel, n, "구 계정에서 나온 값이 남아 있다(해시 일치)")
        code = comment_free(line)
        if re.search(r'\bPhase\s*=\s*"', code):
            fail(rel, n, 'Phase 태그가 남아 있다(Phase = "…")')
        if rel.endswith((".tf",)) and re.search(r"(?<!-)inference(?![-_]worker)", code, re.I):
            fail(rel, n, "inference(Phase 1 잔재)가 코드에 남아 있다")


def check_forbidden_files(files: list[str]) -> None:
    for f in files:
        name = pathlib.PurePosixPath(f).name
        if name.endswith((".tfvars", ".tfvars.json")) or name == "backend.hcl" or ".tfstate" in name or name.endswith((".tfplan", ".plan")):
            fail(f, None, "Git 에 올리면 안 되는 파일(값·State·plan)")
        if name.endswith(".plan.json") or name in {"tfplan.json"}:
            fail(f, None, "plan JSON 에는 계정 ID 가 들어 있다")


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8", errors="replace")


def check_env_folders(files: list[str]) -> None:
    for env in ("dev", "prod"):
        for stack in STACKS:
            base = f"terraform/envs/{env}/{stack}"
            need = ["versions.tf", "providers.tf", "main.tf", "variables.tf", "outputs.tf"]
            for n in need:
                if f"{base}/{n}" not in files:
                    fail(base, None, f"{n} 가 없다")
            if f"{base}/versions.tf" not in files:
                continue
            versions = read(f"{base}/versions.tf")
            m = re.search(r'backend "s3" \{\s*key\s*=\s*"([^"]+)"', versions)
            if not m or m.group(1) != f"{env}/{stack}/terraform.tfstate":
                fail(f"{base}/versions.tf", None, f"backend key 가 {env}/{stack}/terraform.tfstate 이어야 한다(실제 {m.group(1) if m else '없음'})")
            providers = read(f"{base}/providers.tf")
            m = re.search(r'Environment\s*=\s*"([^"]+)"', providers)
            if not m or m.group(1) != env:
                fail(f"{base}/providers.tf", None, f"default_tags 의 Environment 가 {env} 이어야 한다")
            m = re.search(r'Stack\s*=\s*"([^"]+)"', providers)
            if not m or m.group(1) != stack:
                fail(f"{base}/providers.tf", None, f"default_tags 의 Stack 이 {stack} 이어야 한다")
            if f"{base}/main.tf" in files:
                main = read(f"{base}/main.tf")
                if not re.search(rf'env\s*=\s*"{env}"', main) or not re.search(rf'name_prefix\s*=\s*"pg-{env}"', main):
                    fail(f"{base}/main.tf", None, f'locals 의 env 는 "{env}", name_prefix 는 "pg-{env}" 이어야 한다')
                for key in re.findall(r'key\s*=\s*"([^"]+terraform\.tfstate)"', main):
                    if not (key.startswith(f"{env}/") or key == "shared/terraform.tfstate"):
                        fail(f"{base}/main.tf", None, f"remote_state key {key} 는 자기 환경({env}/…) 또는 shared 가 아니다")
                other = "prod" if env == "dev" else "dev"
                if re.search(rf'"{other}[/-]', main) or f"pg-{other}" in main:
                    fail(f"{base}/main.tf", None, f"다른 환경({other}) 이름이 섞여 있다")


def check_modules(files: list[str]) -> None:
    for f in files:
        if f.startswith("terraform/modules/") and f.endswith(".tf"):
            text = read(f)
            code = "\n".join(comment_free(l) for l in text.splitlines())
            if re.search(r'^\s*backend\s+"', code, re.M):
                fail(f, None, "모듈에 backend 블록이 있다(환경 폴더가 가진다)")
            if re.search(r'^\s*provider\s+"', code, re.M):
                fail(f, None, "모듈에 provider 설정 블록이 있다(환경 폴더가 가진다)")


def check_examples(files: list[str]) -> None:
    """*.tfvars.example 은 주석만 있어야 한다(값 = 할당문이 한 줄도 없다)."""
    for f in files:
        if not f.endswith(".tfvars.example"):
            continue
        for n, line in enumerate(read(f).splitlines(), 1):
            if line.strip() and not line.lstrip().startswith("#"):
                fail(f, n, "예제에 주석이 아닌 줄(값 할당)이 있다. 예제에는 입력할 값에 대한 설명만 적는다")


def check_no_defaults(files: list[str]) -> None:
    """variables.tf 의 variable 블록에 default 가 없어야 한다(값은 terraform.tfvars 가 가진다)."""
    for f in files:
        if not f.endswith("variables.tf"):
            continue
        depth_var = False
        depth = 0
        for n, line in enumerate(read(f).splitlines(), 1):
            code = comment_free(line)
            if re.match(r'\s*variable\s+"', code):
                depth_var, depth = True, 0
            if depth_var:
                if depth == 1 and re.match(r'\s*default\s*=', code):
                    fail(f, n, "variable 에 default 가 있다. 값은 terraform.tfvars 로 옮긴다")
                depth += code.count("{") - code.count("}")
                if depth <= 0 and "}" in code:
                    depth_var = False


# 값 자체가 식별·접속 정보라 어느 추적 파일에도 있으면 안 되는 변수들
SENSITIVE_VARS = ("alb_ingress_cidrs", "eks_public_access_cidrs", "budget_alert_emails", "admin_user_names", "zone_name")
# 공개돼도 되는 값(리전, 프로젝트 이름, 공개 저장소 주소)은 검사에서 뺀다
PUBLIC_VARS = ("aws_region", "project_name", "github_repository", "github_repository_id", "github_dev_branch", "github_prod_branch")


def tfvars_values() -> tuple[set[str], set[str]]:
    sensitive: set[str] = set()
    settings: set[str] = set()
    for p in (ROOT / "terraform").rglob("terraform.tfvars"):
        text = p.read_text(encoding="utf-8", errors="replace")
        cur = None
        for line in text.splitlines():
            code = comment_free(line)
            m = re.match(r"\s*([A-Za-z0-9_]+)\s*=", code)
            if m:
                cur = m.group(1)
            for v in re.findall(r'"([^"<>]{5,})"', code):
                if cur in PUBLIC_VARS:
                    continue
                if cur in SENSITIVE_VARS:
                    sensitive.add(v)
                elif re.search(r"[0-9]", v) and len(v) >= 6:
                    settings.add(v)  # 숫자가 든 구체적 설정값(CIDR, 인스턴스 종류, 버전, 시간대)만 본다. backend/single 같은 일반 낱말은 제외
    return sensitive, settings


def check_real_values_not_leaked(files: list[str]) -> None:
    """로컬 terraform.tfvars 의 값이 추적 파일에 새지 않는지 본다.
    - 식별·접속 정보(IP, 이메일, 도메인, 사용자 이름): 모든 추적 파일에서 금지
    - 인프라 설정값(인스턴스 종류, 버전, 시간대 등): README 와 예제에서 금지(설명 문서가 실제 설정을 복제하지 않게)
    """
    sensitive, settings = tfvars_values()
    if not sensitive and not settings:
        return
    for f in files:
        p = ROOT / f
        if not p.is_file() or f == "scripts/check-static.py":
            continue
        text = read(f)
        for v in sensitive:
            if v in text:
                fail(f, None, "로컬 terraform.tfvars 의 식별·접속 정보가 추적 파일에 들어 있다(값은 가리고 파일 이름만 보고한다)")
        if f.endswith(".md") or f.endswith(".tfvars.example"):
            for v in settings:
                if v in text:
                    fail(f, None, "로컬 terraform.tfvars 의 인프라 설정값이 설명 문서·시험·예제에 들어 있다(값은 가리고 파일 이름만 보고한다)")


def check_github_oidc(files: list[str]) -> None:
    """GitHub OIDC 신뢰 정책: aud, sub, ref, repository_id 가 모두 있어야 하고(AND), 브랜치를 sub 에 섞거나 develop 을 직접 적지 않는다."""
    f = "terraform/shared/github_oidc.tf"
    if f not in files:
        fail(f, None, "GitHub OIDC 정의 파일이 없다")
        return
    code = "\n".join(comment_free(x) for x in read(f).splitlines())
    for key in ("aud", "sub", "ref", "repository_id"):
        if f"token.actions.githubusercontent.com:{key}" not in code:
            fail(f, None, f"신뢰 정책에 {key} 조건이 없다")
    if re.search(r'variable\s*=\s*"token[.]actions[.]githubusercontent[.]com:ref"\s*\n\s*values', code) is None:
        fail(f, None, "ref 조건이 없거나 형식이 다르다")
    if re.search(r':ref:refs/heads', code):
        fail(f, None, "sub 에 브랜치(ref:refs/heads/…)를 넣지 않는다. 브랜치는 ref 조건으로 AND 한다")
    if re.search(r'refs/heads/(develop|main|dev)\b', code):
        fail(f, None, "브랜치 이름을 코드에 적지 않는다(변수 github_dev_branch / github_prod_branch)")
    ref_block = re.search(r'condition\s*\{[^}]*:ref"[^}]*\}', code)
    if ref_block and "StringEquals" not in ref_block.group(0):
        fail(f, None, "ref 조건은 StringEquals 여야 한다(와일드카드 금지)")


def main() -> int:
    files = tracked_files()
    check_forbidden_files(files)
    for f in files:
        p = ROOT / f
        if p.is_file() and is_text(p) and f != "scripts/check-static.py":
            check_text(f, read(f))
    check_env_folders(files)
    check_modules(files)
    check_examples(files)
    check_no_defaults(files)
    check_github_oidc(files)
    check_real_values_not_leaked(files)
    if problems:
        print(f"위반 {len(problems)}건")
        for p in problems:
            print(" -", p)
        return 1
    print(f"정적 검사 통과: 추적 파일 {len(files)}개, 환경 폴더 {2 * len(STACKS)}개")
    return 0


if __name__ == "__main__":
    sys.exit(main())
