# aiboot

[English](README.md) · **한국어**

PC를 켜면 로컬 LLM 서버 하나만 뜨고, OpenAI 호환 API로 답합니다.
aiboot은 그런 작은 부팅 이미지(리눅스 커널, GPU 드라이버, 추론 서버 하나)를
만드는 스크립트와 그 측정 기록입니다.

상태: **연구 단계, 비공개, 실물 PC 부팅 전.** 아래 수치는 모두 가상 머신이나
일반 데스크톱 OS에서 잰 것입니다. 수치를 인용하기 전에 "아직 확인하지 않은 것"을
먼저 읽어 주세요.

## 빠른 시작

KVM이 되는 x86-64 리눅스(Ubuntu 26.04, WSL2에서 확인)에서:

```sh
./aiboot doctor                       # 이 PC에 빠진 것 확인
./aiboot build amd                    # 또는 nvidia, unified (필요한 것을 받아 빌드)
./aiboot test amd                     # QEMU에서 모든 시나리오로 부팅해 표로 출력
./aiboot usb amd stick.img model.gguf # 모델 파티션이 붙은 UEFI USB 이미지 "파일"
./aiboot boot-usb stick.img           # 그 파일을 OVMF에서 USB 장치로 부팅해 점검
```

`./aiboot usb`는 파일만 만듭니다. USB에 쓰면 USB 내용이 지워지므로 그 단계는 사람이 직접 합니다.
USB의 FAT 파티션에는 설정 파일 `aiboot.txt`가 있어서, 어느 OS에서든 열어 `aicollect=1`, `aictx=`,
`aikey=` 같은 옵션을 적을 수 있습니다.

## 지금 있는 것 (2026-11-28)

| 이미지 | 대상 | 모델 뺀 크기 | QEMU 시작부터 `/health` (GPU 없음) | 최소 RAM |
|---|---|---|---|---|
| `amd` (Buildroot, 커널 내장 amdgpu, Mesa RADV, llama.cpp b8117 Vulkan) | AMD Radeon | 커널 18MB + rootfs 22.5MB, 또는 EFI 파일 하나 64MB | 2.1~3.4초. 4B 모델 USB를 UEFI로 부팅하면 15.1초 | 768MB |
| `nvidia` (Ubuntu 커널, NVIDIA 공개 모듈, Vulkan llama.cpp 0fb8f15, OpenCuda는 선택) | NVIDIA | zstd 약 160MB + 내장 모델 | 4.0~6.4초. 4B USB로 27.6초 | 3GB |
| `unified` (PCI 제조사 번호로 NVIDIA·AMD·Intel·CPU 선택) | 어느 x86-64 PC든 | zstd 약 260MB + 내장 모델 | 4.2~13.7초. USB로 19.4초 | 4GB |

세 이미지 모두 [docs/contract.md](docs/contract.md)를 따릅니다.
- 8080 포트에서 같은 API를 내고, 모델 id는 파일 이름입니다.
- 콘솔에 `[aiboot]` 단계 줄을 찍고, 서버 로그를 남깁니다.
- 꽂힌 유선 포트 어디서든 DHCP를 씁니다.
- `.gguf`가 든 파티션의 모델을 씁니다(USB·NVMe는 나타날 때까지 기다림).
- 접속 키는 파일로 받습니다.
- `aicollect=1`로 셸 없이 증거를 모읍니다.

시나리오 결과(통합 16/16, NVIDIA 15/15, AMD 13/13): [images/common/README.md](images/common/README.md)

macOS에는 부팅 이미지가 없습니다. 같은 API를 `llama-server`(Metal)가 launchd 사용자 에이전트로
제공합니다(`hosts/macos`).

측정값과 조건: [docs/results/2026-11-28.md](docs/results/2026-11-28.md)

## 아직 확인하지 않은 것

- 어느 이미지도 실물 PC에서 USB로 부팅해 보지 않았습니다. 위의 "USB"는 QEMU와 OVMF에서 흉내 낸 것입니다.
- 어느 이미지도 GPU로 추론해 보지 않았습니다. QEMU에는 GPU가 없어 모두 CPU로 대신 돌았습니다.
  소프트웨어 Vulkan(lavapipe)으로 Vulkan 경로가 처음부터 끝까지 동작하는 것만 확인했습니다.
- NVIDIA Vulkan 드라이버는 Windows에서만 쟀고, 리눅스에서는 돌려 본 적이 없습니다.
- 실물 랜 카드와 USB는 확인하지 않았습니다. QEMU의 e1000e, igb, virtio, xhci+usb-storage, NVMe 장치로만 시험했습니다.
- Secure Boot: 이미지가 서명되지 않아 꺼야 합니다.
- NVIDIA 드라이버·펌웨어와 각 모델의 재배포 조건을 검토하지 않았습니다. 이 저장소에는 그것들을 넣지 않습니다.
## 폴더

| 경로 | 내용 |
|---|---|
| `images/amd-buildroot/` | AMD 이미지의 Buildroot 외부 트리와 빌드·부팅 스크립트 |
| `aiboot` | 진입점: doctor, build, test, usb, boot-usb |
| `images/common/` | 공통 init, 실기용 부품, QEMU 시나리오 시험, USB 이미지와 부팅 스크립트 ([README](images/common/README.md)) |
| `images/nvidia/` | NVIDIA 이미지: 드라이버 받기, Vulkan(기본) 또는 OpenCuda llama-server, initramfs |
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
