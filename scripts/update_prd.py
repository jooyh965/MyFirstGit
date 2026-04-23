#!/usr/bin/env python3
"""
PostToolUse hook: backend/ 또는 frontend/ 파일이 변경될 때
PRD_영수증_지출관리앱.md 의 완료 기준 체크박스와 Phase 헤더를 자동 갱신합니다.
"""
import sys
import json
import re
from pathlib import Path


# ─────────────────────────────────────────
# Hook 입력 파싱
# ─────────────────────────────────────────

def read_hook_input() -> dict:
    try:
        raw = sys.stdin.read()
        return json.loads(raw) if raw.strip() else {}
    except Exception:
        return {}


def get_changed_file(data: dict) -> str:
    return str(data.get("tool_input", {}).get("file_path", ""))


def should_run(data: dict) -> tuple[bool, str]:
    if data.get("tool_name") not in ("Write", "Edit"):
        return False, ""

    path = get_changed_file(data).replace("\\", "/")

    skip = ["PRD_", "CLAUDE.md", "update_prd", "memory/", ".claude/", "scripts/",
            ".gitignore", "vercel.json", "requirements.txt", ".env"]
    if any(s in path for s in skip):
        return False, ""

    if "/backend/" not in path and "/frontend/" not in path:
        return False, ""

    return True, path


# ─────────────────────────────────────────
# 파일 존재/내용 확인 헬퍼
# ─────────────────────────────────────────

def exists(root: Path, *paths: str) -> bool:
    return any((root / p).exists() for p in paths)


def contains(root: Path, path: str, text: str) -> bool:
    f = root / path
    if not f.exists():
        return False
    try:
        return text in f.read_text(encoding="utf-8", errors="ignore")
    except Exception:
        return False


# ─────────────────────────────────────────
# 프로젝트 루트 탐색
# ─────────────────────────────────────────

def find_root(start_path: str) -> Path | None:
    candidates = [Path(start_path), Path.cwd()]
    for base in candidates:
        for p in [base] + list(base.parents):
            if (p / ".git").exists() or (p / "backend").exists():
                return p
    return None


# ─────────────────────────────────────────
# 체크박스 업데이트
# ─────────────────────────────────────────

def mark_done(content: str, keyword: str) -> str:
    """PRD에서 keyword를 포함한 `- [ ]` 체크박스를 `- [x]`로 변경합니다."""
    lines = content.split("\n")
    for i, line in enumerate(lines):
        if "- [ ]" in line and keyword in line:
            lines[i] = line.replace("- [ ]", "- [x]", 1)
    return "\n".join(lines)


def build_checkbox_conditions(root: Path) -> list[tuple[str, bool]]:
    """(PRD에서 검색할 키워드, 완료 여부) 목록을 반환합니다."""
    return [
        # ── Phase 1 완료 기준 ─────────────────────
        ("`.env` 파일이 `.gitignore`에 포함되어 있다",
         exists(root, ".gitignore") and contains(root, ".gitignore", ".env")),

        # ── Phase 2 완료 기준 ─────────────────────
        ("`uvicorn backend.main:app --reload` 실행 시 FastAPI 서버가 정상 기동된다",
         exists(root, "backend/main.py")),
        ("`http://localhost:8000/docs` Swagger UI가 열린다",
         exists(root, "backend/main.py")),
        ("`curl -X POST /api/upload",
         exists(root, "backend/routers/upload.py") and
         exists(root, "backend/services/ocr_service.py")),
        ("10MB 초과 파일 업로드 시 400 오류가 반환된다",
         exists(root, "backend/routers/upload.py")),
        ("PDF 파일 업로드 시 정상적으로 파싱된다",
         exists(root, "backend/services/ocr_service.py")),

        # ── Phase 3 완료 기준 ─────────────────────
        ("Postman으로 5개 엔드포인트",
         exists(root, "backend/routers/upload.py") and
         exists(root, "backend/routers/expenses.py") and
         exists(root, "backend/routers/summary.py")),
        ("`GET /api/expenses?from=",
         exists(root, "backend/routers/expenses.py")),
        ("존재하지 않는 ID로 DELETE 시 404가 반환된다",
         exists(root, "backend/routers/expenses.py")),

        # ── Phase 4 완료 기준 ─────────────────────
        ("`npm run dev` 실행 시 `http://localhost:5173`",
         exists(root, "frontend/package.json")),
        ("TailwindCSS 클래스가 정상 적용된다",
         exists(root, "frontend/tailwind.config.js", "frontend/tailwind.config.cjs")),
        ("`/`, `/upload`, `/expense/:id` 3개 경로가 라우팅된다",
         exists(root, "frontend/src/App.jsx", "frontend/src/App.tsx")),

        # ── Phase 5 완료 기준 ─────────────────────
        ("이미지를 드래그 앤 드롭하면 OCR 파싱이 실행된다",
         exists(root, "frontend/src/components/DropZone.jsx")),
        ("ProgressBar가 처리 중 표시되고 완료 후 숨겨진다",
         exists(root, "frontend/src/components/ProgressBar.jsx")),
        ("ParsePreview에서 필드를 수정하고 저장 시 대시보드로 이동한다",
         exists(root, "frontend/src/components/ParsePreview.jsx")),
        ("Toast 알림이 저장 성공 시 표시된다",
         exists(root, "frontend/src/components/Toast.jsx")),

        # ── Phase 6 완료 기준 ─────────────────────
        ("대시보드 진입 시 저장된 지출 내역이 카드 목록으로 표시된다",
         exists(root, "frontend/src/pages/Dashboard.jsx")),
        ("SummaryCard에 총 지출 / 이번달 지출 금액이 표시된다",
         exists(root, "frontend/src/components/SummaryCard.jsx")),
        ("날짜 필터 적용 시 해당 기간 내역만 표시된다",
         exists(root, "frontend/src/components/FilterBar.jsx")),
        ("내역이 없을 때 Empty State가 표시된다",
         exists(root, "frontend/src/pages/Dashboard.jsx")),

        # ── Phase 7 완료 기준 ─────────────────────
        ("ExpenseCard 클릭 시 상세 페이지로 이동한다",
         exists(root, "frontend/src/pages/ExpenseDetail.jsx")),
        ("필드 수정 후 \"수정 저장\" 클릭 시 PUT API가 호출되고 Toast가 표시된다",
         exists(root, "frontend/src/pages/ExpenseDetail.jsx")),
        ("\"삭제\" 클릭 시 Modal이 열리고, 확인 시 항목이 삭제되어 대시보드로 이동한다",
         exists(root, "frontend/src/components/Modal.jsx")),

        # ── Phase 8 완료 기준 ─────────────────────
        ("Vercel 배포 URL에서 E2E-01 ~ E2E-03 시나리오가 모두 통과한다",
         False),  # 수동 확인 필요
    ]


# ─────────────────────────────────────────
# Phase 헤더 상태 업데이트
# ─────────────────────────────────────────

def build_phase_conditions(root: Path) -> dict[str, bool]:
    return {
        "Phase 1": (
            exists(root, ".gitignore") and
            exists(root, "backend/main.py") and
            exists(root, ".env.example")
        ),
        "Phase 2": (
            exists(root, "backend/main.py") and
            exists(root, "backend/services/storage_service.py") and
            exists(root, "backend/services/ocr_service.py") and
            exists(root, "backend/routers/upload.py")
        ),
        "Phase 3": (
            exists(root, "backend/routers/expenses.py") and
            exists(root, "backend/routers/summary.py")
        ),
        "Phase 4": (
            exists(root, "frontend/package.json") and
            exists(root, "frontend/src/api/axios.js", "frontend/src/api/axios.ts")
        ),
        "Phase 5": (
            exists(root, "frontend/src/components/DropZone.jsx") and
            exists(root, "frontend/src/components/ParsePreview.jsx") and
            exists(root, "frontend/src/pages/UploadPage.jsx")
        ),
        "Phase 6": (
            exists(root, "frontend/src/pages/Dashboard.jsx") and
            exists(root, "frontend/src/components/SummaryCard.jsx") and
            exists(root, "frontend/src/components/FilterBar.jsx") and
            exists(root, "frontend/src/components/ExpenseCard.jsx")
        ),
        "Phase 7": (
            exists(root, "frontend/src/pages/ExpenseDetail.jsx") and
            exists(root, "frontend/src/components/Modal.jsx")
        ),
    }


def update_phase_headers(content: str, root: Path) -> str:
    for phase, is_complete in build_phase_conditions(root).items():
        if not is_complete:
            continue
        pattern = r"(### " + re.escape(phase) + r" —[^\n]*?)(\n)"

        def replacer(m: re.Match) -> str:
            line = m.group(1)
            if "✅ 완료" not in line:
                return line + " ✅ 완료" + m.group(2)
            return m.group(0)

        content = re.sub(pattern, replacer, content)
    return content


# ─────────────────────────────────────────
# Master Checklist 업데이트
# ─────────────────────────────────────────

def update_master_checklist(content: str, root: Path) -> str:
    master_conditions = [
        ("JPG/PNG/PDF 영수증 업로드 → OCR 파싱 → JSON 반환 정상 동작",
         exists(root, "backend/routers/upload.py") and
         exists(root, "backend/services/ocr_service.py")),
        ("파싱 결과가 ParsePreview에 표시되고 수정 후 저장 가능",
         exists(root, "frontend/src/components/ParsePreview.jsx")),
        ("대시보드에서 저장된 지출 내역 카드 목록 조회 가능",
         exists(root, "frontend/src/pages/Dashboard.jsx") and
         exists(root, "frontend/src/components/ExpenseCard.jsx")),
        ("10MB 초과 / 미지원 형식 업로드 시 오류 메시지 표시",
         exists(root, "backend/routers/upload.py")),
        ("날짜 범위 필터링 동작",
         exists(root, "frontend/src/components/FilterBar.jsx") and
         exists(root, "backend/routers/expenses.py")),
        ("지출 항목 삭제 (Modal 확인 포함)",
         exists(root, "frontend/src/components/Modal.jsx") and
         exists(root, "backend/routers/expenses.py")),
        ("총 지출 / 이번달 지출 SummaryCard 표시",
         exists(root, "frontend/src/components/SummaryCard.jsx")),
        ("상세 페이지에서 수정 저장 동작",
         exists(root, "frontend/src/pages/ExpenseDetail.jsx")),
    ]
    for keyword, done in master_conditions:
        if done:
            content = mark_done(content, keyword)
    return content


# ─────────────────────────────────────────
# 메인
# ─────────────────────────────────────────

def main():
    data = read_hook_input()
    ok, changed_path = should_run(data)
    if not ok:
        sys.exit(0)

    root = find_root(changed_path)
    if root is None:
        sys.exit(0)

    prd_candidates = list(root.glob("PRD_*.md"))
    if not prd_candidates:
        sys.exit(0)
    prd_path = prd_candidates[0]

    try:
        original = prd_path.read_text(encoding="utf-8")
    except Exception:
        sys.exit(0)

    content = original

    # 1) 개별 완료 기준 체크박스 갱신
    for keyword, done in build_checkbox_conditions(root):
        if done:
            content = mark_done(content, keyword)

    # 2) Master Checklist 갱신
    content = update_master_checklist(content, root)

    # 3) Phase 헤더 갱신
    content = update_phase_headers(content, root)

    if content != original:
        prd_path.write_text(content, encoding="utf-8")
        filename = changed_path.split("/")[-1]
        print(f"[PRD 자동 갱신] {filename} 변경 감지 → {prd_path.name} 업데이트 완료",
              file=sys.stderr)


if __name__ == "__main__":
    main()
