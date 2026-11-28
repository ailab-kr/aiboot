# aiboot

[English](README.md) · **한국어**

PC를 켜면 로컬 LLM 서버 하나만 뜨고, OpenAI 호환 API로 답합니다.
aiboot은 그런 작은 부팅 이미지(리눅스 커널, GPU 드라이버, 추론 서버 하나)를
만드는 스크립트와 그 측정 기록입니다.

상태: **연구 단계, 비공개, 실물 PC 부팅 전.** 아래 수치는 모두 가상 머신이나
일반 데스크톱 OS에서 잰 것입니다. 수치를 인용하기 전에 "아직 확인하지 않은 것"을
먼저 읽어 주세요.

## 지금 있는 것 (2026-11-28)

| 이미지 | 크기 | 전원부터 `/health`까지 (QEMU, GPU 없음) | 만든 곳 |
|---|---|---|---|
| AMD (Buildroot, 커널 내장 amdgpu, Mesa RADV, llama.cpp Vulkan) | 커널 18.3MB + 시스템 22.5MB, 모델 별도 | 1.6~2.3초 | 미니 PC |
| NVIDIA (공개 커널 모듈, 드라이버 사용자 영역, OpenCuda로 빌드한 llama.cpp) | 741MB (모델 610MB 포함) | 2.6초 | 워크스테이션 |
| 통합 (PCI 제조사 번호로 NVIDIA·AMD·Intel·없음 중 선택) | initrd 867MB | 2.6초 | 워크스테이션 |

macOS에는 부팅 이미지가 없습니다. 같은 API를 `llama-server`(Metal)가
launchd 사용자 에이전트로 제공합니다(`hosts/macos`).

측정값과 조건: [docs/results/2026-11-28.md](docs/results/2026-11-28.md)

## 아직 확인하지 않은 것

- 어느 이미지도 실물 PC에서 USB로 부팅해 보지 않았습니다.
- 어느 이미지도 GPU로 추론해 보지 않았습니다. QEMU에 GPU가 없어 부팅 시험에서는
  모두 CPU로 대신 돌았습니다.
- `main`의 NVIDIA·통합 이미지 스크립트는 위 시간을 잰 뒤에 NVIDIA에서 Vulkan을 쓰도록
  바뀌었고, 그 뒤로 이미지를 다시 빌드하거나 부팅하지 않았습니다. NVIDIA Vulkan 드라이버는
  Windows에서만 쟀고 리눅스에서는 돌려 본 적이 없습니다.
- Secure Boot: 이미지가 서명되지 않아 꺼야 합니다.
- NVIDIA 드라이버·펌웨어와 각 모델의 재배포 조건을 검토하지 않았습니다.
  이 저장소에는 그것들을 넣지 않습니다.
- 위 부팅 시간은 커널과 initrd를 직접 적재한 QEMU의 시작 시점부터입니다.
  펌웨어, 부트로더, USB 읽기 시간은 들어 있지 않습니다. GRUB을 거친 CD 부팅은
  한 번 51초가 걸렸고 대부분 initrd를 읽는 시간이었습니다.

## 폴더

| 경로 | 내용 |
|---|---|
| `images/amd-buildroot/` | AMD 이미지의 Buildroot 외부 트리와 빌드·부팅 스크립트 |
| `images/common/` | 아래 두 이미지가 함께 쓰는 버전 고정, 기본 부품 받기, QEMU 부팅, ISO 스크립트 |
| `images/nvidia/` | NVIDIA 이미지: 드라이버 받기, OpenCuda로 빌드한 llama-server, initramfs |
| `images/unified/` | 부팅 때 GPU 경로를 고르는 이미지: AMD·Intel 부품, Vulkan llama-server, initramfs |
| `hosts/macos/` | launchd 에이전트 설치·상태·해제, 시간 측정 스크립트 |
| `tools/` | `smoke.py`: 모든 대상에 쓰는 점검 하나, `collect.sh`: 부팅 한 번의 증거 모으기(초안) |
| `docs/contract.md` | 모든 대상이 지키는 것(API, 포트, 부팅 로그, 커널 인자) |
| `docs/hardware-boot-checklist.ko.md` | 실물 PC 첫 부팅의 순서와 남길 증거 |
| `experiments/llm-asm/` | 운영체제 없이 LLM을 부팅하는 실험 메모 |
| `docs/results/` | 날짜별 측정 기록 |
| `docs/HANDOVER.ko.md` | 2026-11-28, 주관이 AMD 미니 PC 세션으로 바뀐 시점의 상태 |

## 규칙

- 측정한 것만 조건과 함께 적습니다. 확인하지 않은 것은 "아직 확인하지 않은 것"에 둡니다.
- 모델, 제조사 드라이버, 펌웨어, 빌드된 이미지, 실행 파일은 넣지 않습니다.
  스크립트가 받아 옵니다.
- 커밋하는 파일에 PC 경로, 계정 이름, 고객 이름을 넣지 않습니다.

## 관련 프로젝트

- [OpenCuda](https://github.com/ailab-kr/opencuda): 제조사 툴킷 없이 CUDA 프로그램을
  빌드합니다. NVIDIA 이미지의 추론 서버에 씁니다.
- [llama.cpp](https://github.com/ggml-org/llama.cpp): 추론 서버.
- [llm.asm](https://github.com/alesha-pro/llm.asm): 이 실험의 출발점.

## 라이선스

Apache-2.0. `LICENSE`와 `NOTICE`를 보세요.
