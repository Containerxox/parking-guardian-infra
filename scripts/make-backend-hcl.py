#!/usr/bin/env python3
"""terraform/backend.hcl(모든 폴더가 공유하는 State 저장 설정)을 만든다. 파일은 Git 에 올라가지 않는다.

    python scripts/make-backend-hcl.py --account-id <12자리 계정 ID> --project-name <프로젝트 이름> --region <리전>

언제 쓰나: bootstrap 을 apply 한 직후에는 `terraform output -raw backend_hcl > ../backend.hcl` 이 가장 정확하다(README).
이 스크립트는 같은 내용을 "계정 ID 만 알면" 만들어 주는 보조 도구다. 버킷 이름 규칙은 bootstrap 과 같다:
    <project_name>-tfstate-<계정 ID>        (bootstrap/main.tf 의 local.state_bucket_name)
계정 ID 는 AWS 콘솔 오른쪽 위 메뉴나 `aws sts get-caller-identity --query Account` 로 확인한다.
AWS 에 접속하지 않는다. 이미 backend.hcl 이 있으면 덮어쓰지 않는다(--force 로만).
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

TARGET = pathlib.Path(__file__).resolve().parents[1] / "terraform" / "backend.hcl"
TEMPLATE = '''bucket       = "{project}-tfstate-{account}"
region       = "{region}"
encrypt      = true # SSE-S3(AES-256)
use_lockfile = true
'''


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--account-id", required=True)
    ap.add_argument("--region", required=True, help="bootstrap 의 aws_region 과 같은 값")
    ap.add_argument("--project-name", required=True, help="bootstrap 의 project_name 과 같은 값")
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args()
    if not re.fullmatch(r"[0-9]{12}", args.account_id):
        print("계정 ID 는 12자리 숫자여야 한다.", file=sys.stderr)
        return 2
    if TARGET.exists() and not args.force:
        print(f"이미 있다(덮어쓰지 않음): {TARGET}", file=sys.stderr)
        return 2
    TARGET.write_text(TEMPLATE.format(project=args.project_name, account=args.account_id, region=args.region), encoding="utf-8", newline="\n")
    print(f"만들었다: {TARGET} (Git 제외 파일)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
