# agentic-factorio-lab

> **AI agent 와 함께 설계하고, AI agent 로 개발한 프로젝트입니다.**
> 사람은 요구사항·결정·리뷰를 맡고, Claude Code agent 가 스펙·테스트·구현·검증·PR 을 맡습니다.

Factorio Space Age 에서 메가시티를 지으며 업적 88개(기본 59 + Space Age 29)를 모두 따는 것을 돕는 게임 내 모드입니다.
진척(해금 기술)에 맞춘 기차 시티블록 청사진을 모드가 자동으로 만들고, 행성 5곳(나우비스·불카누스·풀고라·글레바·아킬로)의 배치를 안내합니다.

## 데모

준비 중입니다. 첫 동작 버전이 나오면 게임 화면 녹화를 이 자리에 둡니다.

## 개발 흐름

```mermaid
flowchart LR
  H[사람<br/>요구사항·결정·리뷰] -->|이슈| S
  subgraph A[Claude Code agent]
    direction LR
    S[스펙<br/>/adk:spec] --> T[테스트 먼저<br/>/adk:tdd]
    T --> V[스펙 대조 검증<br/>/adk:verify]
    V --> P[PR<br/>/adk:ship]
  end
  P --> R[GitHub<br/>CI + Claude 리뷰]
  R -->|지적 반영| T
  R -->|결정 필요| H
  R -->|통과| M[main]
```

- 모든 기능은 스펙(요구사항 ID·Given-When-Then·TC 번호)에서 시작하고, 테스트 이름이 TC 번호로 스펙과 이어집니다.
- 확인되지 않은 항목(`[확인필요]`)이 하나라도 남은 스펙은 구현하지 않습니다.
- 로컬과 CI 가 같은 검증 명령을 돌리고, 커밋·merge 직전 hook 이 검증·리뷰 결과를 확인합니다.

## 기록 따라가기

| 보고 싶은 것 | 위치 |
| --- | --- |
| 무엇을 왜 만드는가 | [스펙 색인](docs/specification.md) |
| 스펙 작성 규칙 | [docs/rules_spec.md](docs/rules_spec.md) |
| agent 가 따르는 규칙 | [CLAUDE.md](CLAUDE.md) |
| 작업 단위와 결정 | [Issues](../../issues?q=is%3Aissue) |
| 변경·리뷰·검증 기록 | [Pull requests](../../pulls?q=is%3Apr) |

## 기술 스택

- Factorio 2.1 모드 (Lua 5.2), 대상 게임 버전 2.1.25 + Space Age
- 테스트: luaunit + Lua 5.2 (게임 밖 단위 테스트), 린트: luacheck
- 개발 절차: [agentic-dev-kit](https://github.com/hwanyu365/agentic-dev-kit) `adk` 플러그인 (Spec-Driven + TDD)
