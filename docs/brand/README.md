# MirrorMan 브랜드

**MirrorMan**을 앱과 문서의 표준 표기로 사용합니다. GitHub 저장소 이름은 `MirrorMan`입니다.

> Control your Android from your Mac.

페도라를 쓴 사람과 노트북, 스마트폰을 아이보리 실루엣으로 묶었습니다. [원본 PNG](mirrorman-mark.png)는 README, macOS 앱 아이콘, DMG 아이콘에 공통으로 사용합니다.

## 컬러

| 색 | HEX | 용도 |
| --- | --- | --- |
| 차콜 | `#171717` | 로고 바탕 |
| 아이보리 | `#F5F3EE` | 로고 심볼과 소개 이미지 배경 |
| 시스템 블루 | macOS `systemBlue` | 선택된 스위치와 슬라이더, 주요 동작 |
| 웜그레이 | `#4A4945` | 설치 아이콘의 어두운 받침 |
| 실버 | `#B9B6AE` | 설치 아이콘의 받침 |
| 잉크 | `#232220` | 아이보리 배경 위의 본문 |

앱 본문과 설정에는 macOS 시스템 글꼴을 사용합니다. 제품명에는 세미볼드, 본문에는 기본 굵기를 적용합니다. 앱의 배경과 본문은 macOS의 라이트·다크 모드를 따릅니다.

## 아이콘 만들기

`scripts/icon.swift`가 같은 PNG에서 macOS 아이콘의 각 해상도를 생성합니다. `scripts/build-dmg.sh`는 앱과 설치 이미지에 아이콘을 적용하고, `scripts/render-readme.sh`는 README 화면을 다시 그립니다.
