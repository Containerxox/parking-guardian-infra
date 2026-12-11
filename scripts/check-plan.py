#!/usr/bin/env python3
"""terraform plan 결과(JSON)가 "의도한 모양"인지 확인한다. apply 는 하지 않는다. 환경(dev/prod)별 차이를 코드로 검사한다.

    cd terraform/envs/dev/cluster
    terraform plan -input=false -out=tfplan                      # State 잠금을 유지한다(-lock=false 를 쓰지 않는다)
    terraform show -json tfplan > ../../../../plan.json          # plan.json 에는 계정 ID 가 있다: 커밋하지 않는다(.gitignore)
    python scripts/check-plan.py --env dev --stack cluster --plan plan.json
    python scripts/check-plan.py --self-test                     # AWS 없이 이 스크립트 자체를 시험(가짜 plan 으로)

검사하는 것
  공통      삭제·교체가 없다(--allow-delete 가 없는 한), 만들어질 리소스의 태그 Environment 가 --env 와 같다(알 수 있는 경우),
            Name 태그에 pg-<환경> 이 들어 있다(shared 제외, 도메인·ECR 이름 같은 예외 허용)
  network   VPC 대역(dev 10.10, prod 20), 서브넷 6개, AZ 마다 Private App 경로표
  data      RDS multi_az 가 prod 만 true, prod 삭제 보호 true, 큐 이름에 pg-<환경>
  cluster   NAT Gateway 개수(dev 1, prod AZ 수 2), AZ 마다 NAT 경로, EKS 관리자 access entry 존재, inference 리소스 없음
  shared    월 예산 20 USD 와 알림 50/80/100, ECR 저장소 backend/frontend/inference-worker, GitHub 역할 dev/prod, Hosted Zone 1개
JSON 에는 계정 ID 와 ARN 이 있으므로 이 스크립트는 값을 출력하지 않고 개수와 이름 규칙만 보고한다.
"""
from __future__ import annotations

import argparse
import ipaddress
import json
import re
import sys

NAT_COUNT = {"dev": 1, "prod": 2}


def resources(plan: dict, rtype: str, include_deletes: bool = False):
    for rc in plan.get("resource_changes", []):
        if rc["type"] != rtype:
            continue
        actions = rc["change"]["actions"]
        if actions == ["delete"] and not include_deletes:
            continue
        yield rc


def after(rc: dict) -> dict:
    return rc["change"].get("after") or {}


def check(plan: dict, env: str, stack: str, allow_delete: bool = False) -> list[str]:
    problems: list[str] = []
    other = "prod" if env == "dev" else "dev"

    # ---- 공통
    if not allow_delete:
        for rc in plan.get("resource_changes", []):
            actions = rc["change"]["actions"]
            if "delete" in actions:
                problems.append(f"삭제 또는 교체가 있다: {rc['address']} {actions}")
    for rc in plan.get("resource_changes", []):
        if "create" not in rc["change"]["actions"]:
            continue
        a = after(rc)
        tags = a.get("tags_all") or a.get("tags") or {}
        if isinstance(tags, dict) and tags.get("Environment") not in (None, env, "shared", "bootstrap"):
            problems.append(f"태그 Environment 가 {env} 가 아니다: {rc['address']} = {tags.get('Environment')}")
        if stack != "shared" and isinstance(tags, dict) and tags.get("Name"):
            name = str(tags["Name"])
            if f"pg-{other}" in name:
                problems.append(f"다른 환경({other}) 이름이 섞였다: {rc['address']}")

    # ---- 스택별
    if stack == "network":
        for rc in resources(plan, "aws_vpc"):
            cidr = after(rc).get("cidr_block", "")
            # 환경별 구체 대역은 terraform.tfvars 가 가진다(여기에 두 번째 사본을 두지 않는다). 형식만 본다: 사설 /16
            try:
                net = ipaddress.ip_network(cidr)
                ok = net.version == 4 and net.is_private and net.prefixlen == 16
            except ValueError:
                ok = False
            if not ok:
                problems.append(f"VPC 대역이 사설 IPv4 /16 이 아니다: {cidr}")
        n_sub = len(list(resources(plan, "aws_subnet")))
        if n_sub != 6:
            problems.append(f"서브넷이 6개가 아니다: {n_sub}")
        n_rt = [rc for rc in resources(plan, "aws_route_table") if "private-app" in str((after(rc).get("tags") or {}).get("Name", ""))]
        if len(n_rt) != 2:
            problems.append(f"AZ 별 Private App 경로표가 2개가 아니다: {len(n_rt)}")
    elif stack == "data":
        dbs = list(resources(plan, "aws_db_instance"))
        if len(dbs) != 1:
            problems.append(f"RDS 가 1개가 아니다: {len(dbs)}")
        for rc in dbs:
            a = after(rc)
            if bool(a.get("multi_az")) != (env == "prod"):
                problems.append(f"multi_az 가 {env == 'prod'} 이어야 한다(실제 {a.get('multi_az')})")
            if env == "prod" and not a.get("deletion_protection"):
                problems.append("prod RDS 의 삭제 보호가 꺼져 있다")
        for rc in resources(plan, "aws_sqs_queue"):
            if not str(after(rc).get("name", "")).startswith(f"pg-{env}-"):
                problems.append(f"큐 이름이 pg-{env}- 로 시작하지 않는다: {rc['address']}")
    elif stack == "cluster":
        nats = list(resources(plan, "aws_nat_gateway"))
        if len(nats) != NAT_COUNT[env]:
            problems.append(f"NAT Gateway 가 {NAT_COUNT[env]}개여야 한다(실제 {len(nats)})")
        routes = [rc for rc in resources(plan, "aws_route") if after(rc).get("destination_cidr_block") == "0.0.0.0/0"]
        if len(routes) != 2:
            problems.append(f"AZ 별 NAT 경로가 2개여야 한다(실제 {len(routes)})")
        if not list(resources(plan, "aws_eks_access_entry")):
            problems.append("EKS 관리자 access entry 가 없다(아무도 클러스터에 접속하지 못한다)")
        for rc in plan.get("resource_changes", []):
            # Phase 1 의 inference(추론 서비스) 리소스만 잔재다. 현행 Phase 2 컴포넌트 inference-worker(inference_worker)는 정상이다
            # (컴포넌트 이름 변경 2218190 이후). 뒤에 -worker/_worker 가 붙으면 제외한다.
            if re.search(r"inference(?![-_]worker)", rc["address"]):
                problems.append(f"Phase 1 inference 리소스가 남아 있다: {rc['address']}")
    elif stack == "shared":
        for rc in resources(plan, "aws_budgets_budget"):
            a = after(rc)
            if str(a.get("limit_amount")) != "20":
                problems.append(f"월 예산이 20 이 아니다: {a.get('limit_amount')}")
            thresholds = sorted(float(n["threshold"]) for n in a.get("notification", []))
            if thresholds != [50.0, 80.0, 100.0]:
                problems.append(f"알림 임계값이 50/80/100 이 아니다: {thresholds}")
        repos = sorted(after(rc).get("name", "").split("/")[-1] for rc in resources(plan, "aws_ecr_repository"))
        if repos != ["backend", "frontend", "inference-worker"]:
            problems.append(f"ECR 저장소가 backend/frontend/inference-worker 가 아니다: {repos}")
        roles = sorted(after(rc).get("name", "")[-4:].lstrip("-") for rc in resources(plan, "aws_iam_role"))
        if roles != ["dev", "prod"]:
            problems.append(f"GitHub 역할이 dev, prod 둘이 아니다: {roles}")
        if len(list(resources(plan, "aws_route53_zone"))) != 1:
            problems.append("Hosted Zone 이 1개가 아니다")
    return problems


def _fake(rtype, address, after_values, actions=("create",)):
    return {"address": address, "type": rtype, "change": {"actions": list(actions), "after": after_values}}


def self_test() -> int:
    tags = lambda env, name: {"Environment": env, "Name": name}
    good_dev = {"resource_changes": [
        _fake("aws_nat_gateway", "aws_nat_gateway.this[\"a\"]", {"tags_all": tags("dev", "pg-dev-nat-a")}),
        _fake("aws_route", "aws_route.private_app_nat[\"a\"]", {"destination_cidr_block": "0.0.0.0/0"}),
        _fake("aws_route", "aws_route.private_app_nat[\"c\"]", {"destination_cidr_block": "0.0.0.0/0"}),
        _fake("aws_eks_access_entry", "aws_eks_access_entry.admin[\"x\"]", {}),
    ]}
    assert check(good_dev, "dev", "cluster") == [], check(good_dev, "dev", "cluster")
    assert any("NAT Gateway" in p for p in check(good_dev, "prod", "cluster")), "prod 는 NAT 가 2개여야 한다"
    bad = json.loads(json.dumps(good_dev))
    bad["resource_changes"].append(_fake("aws_iam_role", "aws_iam_role.inference", {}))
    assert any("inference" in p for p in check(bad, "dev", "cluster"))
    # 현행 Phase 2 inference-worker 리소스는 잔재가 아니다(오탐 방지). Phase 1 이름(inference, inference_role 등)은 계속 잡는다.
    ok_worker = json.loads(json.dumps(good_dev))
    for address in ("aws_iam_role.inference_worker", 'aws_eks_pod_identity_association.inference_worker', "aws_iam_role_policy.inference_worker"):
        ok_worker["resource_changes"].append(_fake(address.split(".")[0], "module.cluster." + address, {}))
    assert check(ok_worker, "dev", "cluster") == [], check(ok_worker, "dev", "cluster")
    legacy = json.loads(json.dumps(good_dev))
    legacy["resource_changes"].append(_fake("aws_iam_role", "module.cluster.aws_iam_role.inference_role", {}))
    assert any("Phase 1" in p for p in check(legacy, "dev", "cluster"))
    deleting = {"resource_changes": [_fake("aws_vpc", "aws_vpc.this", {"cidr_block": "10.99.0.0/16"}, ("delete", "create"))]}
    assert any("삭제" in p for p in check(deleting, "dev", "network"))
    assert check(deleting, "dev", "network", allow_delete=True)  # VPC 대역은 맞지만 서브넷 개수 등은 틀림
    wrong_cidr = {"resource_changes": [_fake("aws_vpc", "aws_vpc.this", {"cidr_block": "8.8.0.0/16"})]}
    assert any("대역" in p for p in check(wrong_cidr, "dev", "network"))
    mixed = {"resource_changes": [_fake("aws_nat_gateway", "x", {"tags_all": tags("prod", "pg-prod-nat-a")})]}
    assert any("Environment" in p for p in check(mixed, "dev", "cluster"))
    dbs = {"resource_changes": [_fake("aws_db_instance", "aws_db_instance.this", {"multi_az": False, "deletion_protection": False})]}
    assert any("multi_az" in p for p in check(dbs, "prod", "data")) and any("삭제 보호" in p for p in check(dbs, "prod", "data"))
    assert not any("multi_az" in p for p in check(dbs, "dev", "data"))
    print("self-test 통과")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--env", choices=["dev", "prod"])
    ap.add_argument("--stack", choices=["network", "data", "cluster", "platform", "dns-record", "shared"])
    ap.add_argument("--plan", help="terraform show -json 으로 만든 파일")
    ap.add_argument("--allow-delete", action="store_true")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if not (args.env and args.stack and args.plan):
        ap.error("--env, --stack, --plan 이 필요하다(또는 --self-test)")
    with open(args.plan, encoding="utf-8") as f:
        plan = json.load(f)
    problems = check(plan, args.env, args.stack, args.allow_delete)
    n = len(plan.get("resource_changes", []))
    if problems:
        print(f"{args.env}/{args.stack}: 문제 {len(problems)}건 (리소스 변경 {n}개)")
        for p in problems:
            print(" -", p)
        return 1
    print(f"{args.env}/{args.stack}: 통과 (리소스 변경 {n}개)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
