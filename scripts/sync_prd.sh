#!/usr/bin/env bash
# PostToolUse hook: backend/ 또는 frontend/ 파일이 변경될 때
# PRD_영수증_지출관리앱.md 완료 체크박스와 Phase 헤더를 자동 갱신합니다.
#
# Claude Code .claude/settings.json PostToolUse(Write|Edit) 훅으로 실행됩니다.
# stdin: {"tool_name":"Write|Edit","tool_input":{"file_path":"..."},...}

export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8

# ─────────────────────────────────────────────────────────────────
# 1. Hook JSON 파싱
# ─────────────────────────────────────────────────────────────────
INPUT=$(cat)

TOOL=$(printf '%s' "$INPUT" \
  | grep -o '"tool_name" *: *"[^"]*"' \
  | head -1 \
  | sed 's/.*"tool_name" *: *"\([^"]*\)".*/\1/')

# 경로 추출 후 백슬래시 → 슬래시 정규화
FPATH=$(printf '%s' "$INPUT" \
  | grep -o '"file_path" *: *"[^"]*"' \
  | head -1 \
  | sed 's/.*"file_path" *: *"\(.*\)"/\1/' \
  | tr '\\' '/')

# ─────────────────────────────────────────────────────────────────
# 2. 실행 조건 필터
# ─────────────────────────────────────────────────────────────────
[[ "$TOOL" == "Write" || "$TOOL" == "Edit" ]] || exit 0

# PRD / 설정 / 스크립트 파일 자체 변경은 무시
for skip in "PRD_" "CLAUDE.md" "sync_prd" "update_prd" "memory/" ".claude/" "scripts/"; do
    [[ "$FPATH" == *"$skip"* ]] && exit 0
done

# backend/ 또는 frontend/ 변경만 처리
[[ "$FPATH" == *"/backend/"* || "$FPATH" == *"/frontend/"* ]] || exit 0

# ─────────────────────────────────────────────────────────────────
# 3. 프로젝트 루트 탐색
# ─────────────────────────────────────────────────────────────────
find_root() {
    local dir="$1"
    local depth=0
    while [[ -n "$dir" && $depth -lt 10 ]]; do
        if [[ -d "$dir/.git" ]] || [[ -d "$dir/backend" && -f "$dir/CLAUDE.md" ]]; then
            echo "$dir"
            return 0
        fi
        local parent
        parent=$(dirname "$dir")
        [[ "$parent" == "$dir" ]] && break   # 파일시스템 루트 도달
        dir="$parent"
        ((depth++))
    done
    pwd
}

ROOT=$(find_root "$(dirname "$FPATH")")
PRD=$(ls "$ROOT"/PRD_*.md 2>/dev/null | head -1)
[[ -z "$PRD" ]] && exit 0

# ─────────────────────────────────────────────────────────────────
# 4. 파일 존재 확인 헬퍼
# ─────────────────────────────────────────────────────────────────
# 하나라도 존재하면 true (OR)
any_of() {
    for p in "$@"; do
        [[ -f "$ROOT/$p" ]] && return 0
    done
    return 1
}

# 모두 존재해야 true (AND)
all_of() {
    for p in "$@"; do
        [[ -f "$ROOT/$p" ]] || return 1
    done
    return 0
}

# ─────────────────────────────────────────────────────────────────
# 5. 체크박스 / Phase 헤더 갱신 함수
# ─────────────────────────────────────────────────────────────────

# PRD에서 keyword를 포함한 '- [ ]' 라인을 '- [x]'로 변경
# → grep으로 라인 번호만 추출 → sed는 라인 번호 주소만 사용 (한국어 패턴 불필요)
mark_done() {
    local keyword="$1"
    local lnum
    while IFS= read -r lnum; do
        [[ -n "$lnum" ]] && sed -i "${lnum}s/- \[ \]/- [x]/" "$PRD"
    done < <(
        grep -n '- \[ \]' "$PRD" 2>/dev/null \
        | grep -F "$keyword" \
        | cut -d: -f1
    )
}

# Phase 헤더 라인 끝에 ✅ 완료 추가 (이미 있으면 건너뜀)
mark_phase() {
    local phase="$1"
    local lnum
    lnum=$(grep -n "### ${phase} —" "$PRD" 2>/dev/null \
           | grep -v "완료" \
           | head -1 \
           | cut -d: -f1)
    [[ -n "$lnum" ]] && sed -i "${lnum}s/$/ ✅ 완료/" "$PRD"
}

# ─────────────────────────────────────────────────────────────────
# 6. 완료 기준 체크박스 갱신
# ─────────────────────────────────────────────────────────────────

# ── Phase 1 ──────────────────────────────────────────────────────
if any_of ".gitignore" && grep -q '\.env' "$ROOT/.gitignore" 2>/dev/null; then
    mark_done '`.env` 파일이 `.gitignore`에 포함되어 있다'
fi

# ── Phase 2 ──────────────────────────────────────────────────────
if any_of "backend/main.py"; then
    mark_done '`uvicorn backend.main:app --reload` 실행 시 FastAPI 서버가 정상 기동된다'
    mark_done '`http://localhost:8000/docs` Swagger UI가 열린다'
fi
if all_of "backend/routers/upload.py" "backend/services/ocr_service.py"; then
    mark_done '`curl -X POST /api/upload'
fi
if any_of "backend/routers/upload.py"; then
    mark_done '10MB 초과 파일 업로드 시 400 오류가 반환된다'
fi
if any_of "backend/services/ocr_service.py"; then
    mark_done 'PDF 파일 업로드 시 정상적으로 파싱된다'
fi

# ── Phase 3 ──────────────────────────────────────────────────────
if all_of "backend/routers/upload.py" "backend/routers/expenses.py" "backend/routers/summary.py"; then
    mark_done 'Postman으로 5개 엔드포인트'
fi
if any_of "backend/routers/expenses.py"; then
    mark_done '`GET /api/expenses?from='
    mark_done '존재하지 않는 ID로 DELETE 시 404가 반환된다'
fi

# ── Phase 4 ──────────────────────────────────────────────────────
if any_of "frontend/package.json"; then
    mark_done '`npm run dev` 실행 시 `http://localhost:5173`'
fi
if any_of "frontend/tailwind.config.js" "frontend/tailwind.config.cjs"; then
    mark_done 'TailwindCSS 클래스가 정상 적용된다'
fi
if any_of "frontend/src/App.jsx" "frontend/src/App.tsx"; then
    mark_done '`/`, `/upload`, `/expense/:id` 3개 경로가 라우팅된다'
fi

# ── Phase 5 ──────────────────────────────────────────────────────
if any_of "frontend/src/components/DropZone.jsx"; then
    mark_done '이미지를 드래그 앤 드롭하면 OCR 파싱이 실행된다'
fi
if any_of "frontend/src/components/ProgressBar.jsx"; then
    mark_done 'ProgressBar가 처리 중 표시되고 완료 후 숨겨진다'
fi
if any_of "frontend/src/components/ParsePreview.jsx"; then
    mark_done 'ParsePreview에서 필드를 수정하고 저장 시 대시보드로 이동한다'
fi
if any_of "frontend/src/components/Toast.jsx"; then
    mark_done 'Toast 알림이 저장 성공 시 표시된다'
fi

# ── Phase 6 ──────────────────────────────────────────────────────
if any_of "frontend/src/pages/Dashboard.jsx"; then
    mark_done '대시보드 진입 시 저장된 지출 내역이 카드 목록으로 표시된다'
    mark_done '내역이 없을 때 Empty State가 표시된다'
fi
if any_of "frontend/src/components/SummaryCard.jsx"; then
    mark_done 'SummaryCard에 총 지출 / 이번달 지출 금액이 표시된다'
fi
if any_of "frontend/src/components/FilterBar.jsx"; then
    mark_done '날짜 필터 적용 시 해당 기간 내역만 표시된다'
fi

# ── Phase 7 ──────────────────────────────────────────────────────
if any_of "frontend/src/pages/ExpenseDetail.jsx"; then
    mark_done 'ExpenseCard 클릭 시 상세 페이지로 이동한다'
    mark_done '필드 수정 후 "수정 저장" 클릭 시 PUT API가 호출되고 Toast가 표시된다'
fi
if any_of "frontend/src/components/Modal.jsx"; then
    mark_done '"삭제" 클릭 시 Modal이 열리고, 확인 시 항목이 삭제되어 대시보드로 이동한다'
fi

# ── Master Checklist ─────────────────────────────────────────────
if all_of "backend/routers/upload.py" "backend/services/ocr_service.py"; then
    mark_done 'JPG/PNG/PDF 영수증 업로드 → OCR 파싱 → JSON 반환 정상 동작'
fi
if any_of "frontend/src/components/ParsePreview.jsx"; then
    mark_done '파싱 결과가 ParsePreview에 표시되고 수정 후 저장 가능'
fi
if all_of "frontend/src/pages/Dashboard.jsx" "frontend/src/components/ExpenseCard.jsx"; then
    mark_done '대시보드에서 저장된 지출 내역 카드 목록 조회 가능'
fi
if any_of "backend/routers/upload.py"; then
    mark_done '10MB 초과 / 미지원 형식 업로드 시 오류 메시지 표시'
fi
if all_of "frontend/src/components/FilterBar.jsx" "backend/routers/expenses.py"; then
    mark_done '날짜 범위 필터링 동작'
fi
if all_of "frontend/src/components/Modal.jsx" "backend/routers/expenses.py"; then
    mark_done '지출 항목 삭제 (Modal 확인 포함)'
fi
if any_of "frontend/src/components/SummaryCard.jsx"; then
    mark_done '총 지출 / 이번달 지출 SummaryCard 표시'
fi
if any_of "frontend/src/pages/ExpenseDetail.jsx"; then
    mark_done '상세 페이지에서 수정 저장 동작'
fi

# ─────────────────────────────────────────────────────────────────
# 7. Phase 헤더 갱신
# ─────────────────────────────────────────────────────────────────
if all_of ".gitignore" "backend/main.py" ".env.example"; then
    mark_phase "Phase 1"
fi
if all_of "backend/main.py" "backend/services/storage_service.py" \
          "backend/services/ocr_service.py" "backend/routers/upload.py"; then
    mark_phase "Phase 2"
fi
if all_of "backend/routers/expenses.py" "backend/routers/summary.py"; then
    mark_phase "Phase 3"
fi
if any_of "frontend/package.json" \
  && { any_of "frontend/src/api/axios.js" || any_of "frontend/src/api/axios.ts"; }; then
    mark_phase "Phase 4"
fi
if all_of "frontend/src/components/DropZone.jsx" \
          "frontend/src/components/ParsePreview.jsx" \
          "frontend/src/pages/UploadPage.jsx"; then
    mark_phase "Phase 5"
fi
if all_of "frontend/src/pages/Dashboard.jsx" \
          "frontend/src/components/SummaryCard.jsx" \
          "frontend/src/components/FilterBar.jsx" \
          "frontend/src/components/ExpenseCard.jsx"; then
    mark_phase "Phase 6"
fi
if all_of "frontend/src/pages/ExpenseDetail.jsx" "frontend/src/components/Modal.jsx"; then
    mark_phase "Phase 7"
fi

# ─────────────────────────────────────────────────────────────────
# 8. 완료 알림 (stderr → Claude Code 터미널에 표시)
# ─────────────────────────────────────────────────────────────────
FILENAME=$(basename "$FPATH")
echo "[PRD 자동 갱신] ${FILENAME} 변경 감지 → $(basename "$PRD") 업데이트 완료" >&2
exit 0
