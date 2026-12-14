# EmoTune 관리자 서버

앱 사용자 전체의 AI 기분 분석을 개발자 키로 대신 처리하고, 관리자 페이지(`/admin`)에서
키 사용량·비용, 피드백, 후원 기록을 봅니다.

| 주소 | 하는 일 |
|---|---|
| `POST /api/mood` | 일기 본문 → 에너지·기분 점수. 본문은 저장·기록하지 않음. 기기별·전체 하루 한도 |
| `POST /api/feedback` | 앱의 "의견 보내기" |
| `POST /api/donation` | 후원 완료 알림 (지금은 모두 테스트로 기록) |
| `GET /api/admin/summary` | 관리자 페이지용 요약 (비밀번호 필요) |
| `/admin` | 관리자 페이지 |

## 처음 배포하기 (Vercel)

1. `admin` 폴더에서 `npx vercel` → 로그인 후 새 프로젝트로 연결
2. Vercel 대시보드 → 프로젝트 → Storage → Upstash Redis 추가 (통계·피드백 저장소)
3. 환경 변수 넣기 (각 명령이 값을 물어봄. 키를 파일에 적지 않아도 됨)
   ```
   npx vercel env add ANTHROPIC_API_KEY production
   npx vercel env add ADMIN_PASSWORD production
   npx vercel env add APP_SHARED_SECRET production
   npx vercel env add MONTHLY_BUDGET_USD production
   ```
   선택: `ANTHROPIC_ADMIN_KEY`(실제 청구 비용 표시), `DAILY_LIMIT_PER_INSTALL`, `DAILY_LIMIT_TOTAL`, `MOOD_ENABLED`.
   각 값의 뜻은 `.env.example` 참고.
4. `npx vercel --prod` 로 배포 → 나온 주소/admin 에서 비밀번호로 열기
5. 앱 쪽: 프로젝트 루트에 `dart_defines.json` 을 만들고(`dart_defines.example.json` 참고)
   `flutter build apk --dart-define-from-file=dart_defines.json`

## 로컬 시험

`.env.local` 에 값을 넣고 `npm run dev`. Redis 연결 정보가 없으면 메모리에 저장합니다.
주의: PC에 `ANTHROPIC_API_KEY` 환경 변수가 있으면 로컬 서버도 그 키로 실제 분석을 합니다.

## 키 관리

- 키·비밀번호는 Vercel 환경 변수(또는 `.env.local`)에만 둡니다. `.env*` 는 `.gitignore` 에 있습니다.
- `APP_SHARED_SECRET` 은 APK 안에 들어가므로 꺼낼 수 있습니다. 진짜 보호 장치는 하루 한도이고,
  필요하면 나중에 Google Play Integrity 검사를 붙입니다.
- 남은 선불 크레딧은 API로 읽을 수 없습니다. Anthropic 콘솔에서 잔액 알림·자동 충전을 켜 두세요.

## 테스트

`npm test` (점수 해석·날짜·비용 계산), `npm run typecheck`
