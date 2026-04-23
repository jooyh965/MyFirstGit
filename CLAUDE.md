# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 프로젝트 개요

영수증 지출 관리 앱 — 영수증 이미지/PDF를 업로드하면 Upstage Vision LLM과 LangChain을 통해 OCR로 파싱하여 구조화된 JSON으로 변환하고, 지출 내역을 조회·관리하는 웹 애플리케이션입니다. 데이터베이스 미사용; 데이터는 `backend/data/expenses.json`에 저장하며, Vercel 서버리스 환경의 파일 시스템 비지속 문제에 대한 클라이언트 측 대안으로 `localStorage`를 병행 사용합니다.

전체 상세 스펙은 `PRD_영수증_지출관리앱.md` (v1.3) 참조. 샘플 영수증 이미지는 `images/` 폴더에 있습니다.

## 개발 명령어

### 백엔드 (Python FastAPI)
```bash
# 프로젝트 루트에서 — 가상환경 생성 및 패키지 설치
python -m venv venv
source venv/bin/activate          # Windows: venv\Scripts\activate
pip install -r backend/requirements.txt

# 개발 서버 실행
uvicorn backend.main:app --reload
# Swagger UI → http://localhost:8000/docs
```

### 프론트엔드 (React + Vite)
```bash
cd frontend
npm install
npm run dev        # http://localhost:5173
npm run build      # 프로덕션 빌드 → dist/
```

### OCR 업로드 테스트 (curl)
```bash
curl -X POST http://localhost:8000/api/upload \
  -F "file=@images/01_emart.png"
```

## 아키텍처

```
frontend/ (React + Vite + TailwindCSS + Axios)
    └── src/
        ├── pages/          Dashboard, UploadPage, ExpenseDetail
        ├── components/     DropZone, ParsePreview, ExpenseCard,
        │                   SummaryCard, FilterBar, Badge, Modal, Toast
        └── api/axios.js    Axios 인스턴스 — baseURL은 VITE_API_BASE_URL에서 주입

backend/ (Python FastAPI)
    ├── main.py             앱 진입점 — CORS 설정, 라우터 등록
    ├── routers/            upload.py, expenses.py, summary.py
    ├── services/
    │   ├── ocr_service.py      LangChain + ChatUpstage 파이프라인
    │   └── storage_service.py  expenses.json 읽기/쓰기
    └── data/expenses.json  지출 레코드 배열 (append 방식)

vercel.json  — /api/* → backend/main.py, /* → frontend/dist 라우팅
```

**데이터 흐름**: `DropZone` → `POST /api/upload` (multipart) → `ocr_service`에서 파일을 base64로 변환 후 엄격한 JSON 시스템 프롬프트와 함께 `ChatUpstage` 호출 → `JsonOutputParser`로 결과 추출 → `storage_service`가 UUID를 부여하여 `expenses.json`에 append 저장 → `ParsePreview`에 표시하여 사용자가 검토·수정 후 최종 저장.

## 주요 설계 결정사항

- **데이터베이스 미사용**: 모든 영속성은 `backend/data/expenses.json`에 의존. Vercel 서버리스에서는 콜드 스타트마다 파일이 초기화될 수 있으므로 프론트엔드의 `localStorage`가 실질적인 영구 저장소 역할을 함. 영속성이 중요하다면 Railway/Render 배포로 전환 권장.
- **Vercel 파일 경로**: `VERCEL=1` 환경변수 감지 시 `storage_service.py`가 자동으로 `/tmp/expenses.json`을 사용.
- **OCR 모델**: Upstage의 `document-digitization-vision`. 시스템 프롬프트에서 JSON만 반환하도록 명시 필수 (다른 텍스트 포함 시 `JsonOutputParser` 실패) — 출력은 `JsonOutputParser`를 통해 처리.
- **PDF 지원**: `pdf2image`로 이미지 변환 후 Upstage에 전송. Poppler 설치 필요; Vercel 서버리스에서 실패할 수 있으므로 이미지 파일로 업로드하도록 안내 필요.

## 환경변수

| 변수명 | 설정 위치 | 용도 |
|--------|-----------|------|
| `UPSTAGE_API_KEY` | `.env` / Vercel 환경변수 | Upstage API 인증 키 |
| `VITE_API_BASE_URL` | `.env` / Vercel 환경변수 | 프론트엔드 API 기본 URL (Vercel에서는 빈값으로 설정 → 동일 도메인 상대 경로 사용) |
| `DATA_FILE_PATH` | 선택사항 | `expenses.json` 경로 지정 (Vercel 감지 시 자동으로 `/tmp/` 사용) |

`.env.example`을 `.env`로 복사 후 `UPSTAGE_API_KEY`를 입력하세요.

## 사용 가능한 MCP 도구

- **context7** — 최신 라이브러리 문서 조회 (LangChain/Upstage 연동 질문 시 활용)
- **playwright** — E2E 테스트용 브라우저 자동화
- **taskmaster-ai** — 작업/스프린트 관리 (`npx task-master-ai`)
- **github** — GitHub API 작업

## 바이브 코딩 3원칙 (PRD §13 기반)

1. **코딩 전 "완료 기준" 정의** — 각 Phase 시작 전 Claude에게 완료 체크리스트 3~5개를 먼저 요청한다.
2. **새 기술은 조사 먼저, 구현 나중** — `langchain-upstage`, `pdf2image`, Vercel Python 서버리스 사용 전 `context7`으로 최신 API를 먼저 확인한다.
3. **버그는 분석 먼저, 수정 나중** — 에러와 관련 코드를 공유하고 원인 분석을 먼저 요청한 뒤, 수정 방향에 동의한 후 진행한다.
