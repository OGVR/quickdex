# Quickdex

Quickdex는 macOS에서 Codex CLI를 탭으로 사용할 수 있는 개인 프로젝트입니다. 현재 시험판이며, Apple Silicon 맥에서 개발했습니다.

## 기능

- Codex CLI 세션을 탭으로 열고 이어서 작업
- 새 세션에 사용할 폴더 선택
- 화면 색상, 글꼴, 글자 크기 설정
- 스킬 검색과 설치: skills.sh의 설치 수와 GitHub 저장소의 별 수 표시
- Codex 답변 완료 알림
- 개인·Business 작업 공간 전환 (실험 기능)
- Codex CLI가 없으면 OpenAI 공식 설치 프로그램 실행 안내

## 실행 전 확인

- Codex는 **Full Access**로 실행됩니다. 명령 실행과 파일 수정에 대해 매번 묻지 않으며, 작업 폴더 밖에도 접근할 수 있습니다.
- 스킬에는 Codex가 따르는 지침과 스크립트가 들어 있습니다. 설치 수나 별 수가 안전성을 보장하지는 않습니다.
- 인기 목록과 검색은 skills.sh의 공개 웹 응답에 의존하며, 사이트 변경에 따라 작동하지 않을 수 있습니다. 목록은 전체 GitHub가 아닌 skills.sh에 색인된 스킬을 대상으로 합니다.
- 작업 공간 전환은 Codex의 실험 기능을 사용합니다. 전환 시 진행 중인 작업에 영향을 줄 수 있고 추가 로그인이 필요할 수 있습니다.
- 이 프로젝트는 개발자 서명과 Apple 공증을 받지 않았으며, 다른 맥에서의 설치와 로그인 과정은 아직 충분히 검증하지 않았습니다.

## 빌드

macOS 13 이상, Xcode와 Swift, Python 3가 필요합니다. Codex CLI의 `skill-installer` 스킬이 설치되어 있어야 스킬 목록과 설치 기능을 앱에 포함할 수 있습니다.

```sh
./build.sh
open dist/Quickdex.app
```

`build.sh`는 현재 사용자의 `~/.codex/skills/.system/skill-installer/scripts`에서 OpenAI 스킬 설치 도우미를 찾아 앱에 복사합니다. `CODEX_HOME`을 설정한 경우 해당 위치를 사용합니다. 프로젝트에는 로그인 정보나 Codex 세션을 포함하지 않습니다.

## 사용한 도구

- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm): 앱 안의 터미널 화면
- [OpenAI Codex](https://github.com/openai/codex): 코딩 에이전트와 공식 설치 프로그램
- [OpenAI Skills](https://github.com/openai/skills): 공식 스킬과 설치 도우미
- [skills.sh](https://skills.sh): 스킬 검색과 설치 횟수

설치 횟수는 skills.sh 집계이며 GitHub 별은 스킬 개별 항목이 아닌 저장소 전체에 대한 수치입니다.
