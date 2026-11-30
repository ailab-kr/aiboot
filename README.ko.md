# aiboot

**PC를 켜면, 로컬 LLM 서버가 됩니다.**

[English](README.md) · **한국어** · [소개 페이지](https://ailab-kr.github.io/aiboot/)

[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![Status: research](https://img.shields.io/badge/status-research-orange.svg)
![Targets: AMD · NVIDIA · Intel · CPU](https://img.shields.io/badge/targets-AMD%20%C2%B7%20NVIDIA%20%C2%B7%20Intel%20%C2%B7%20CPU-informational.svg)

> 이 문서는 [영문 README](README.md)의 한국어판입니다. 두 문서의 내용이 다르면 영문판이 기준입니다.

aiboot은 평범한 x86-64 PC를 로컬 LLM 전용 장비로 바꾸는 작은 부팅 이미지를 만듭니다. USB를 꽂고 전원을
켜면 몇 초 뒤 8080 포트에서 **OpenAI 호환 HTTP API**([llama.cpp](https://github.com/ggml-org/llama.cpp)의
`llama-server`)가 응답합니다.

이미지에는 리눅스 커널, GPU 드라이버, 추론 서버 하나만 들어 있습니다. 데스크톱도 패키지 관리자도 없고,
PC의 디스크에 아무것도 설치하지 않습니다.

```
  전원 ──▶ UEFI ──▶ 커널 + initramfs ──▶ GPU 드라이버 ──▶ 네트워크(DHCP) ──▶ 모델 ──▶ llama-server :8080
               (USB에서)              (amdgpu / nvidia / i915·xe)           (USB에서)
```

> **상태: 연구 단계.**
> - 모든 이미지를 가상 머신(QEMU/KVM)에서 빌드하고 부팅하고 시험했습니다. UEFI 펌웨어로 USB 이미지를
>   부팅하는 것도 포함합니다.
> - GPU 속도는 일반 데스크톱 OS에서 잰 값입니다.
> - **실제 PC에서 부팅한 적은 아직 없고, 이미지 안에서 GPU로 추론한 적도 없습니다.** 사용하기 전에
>   [아직 확인하지 않은 것](#아직-확인하지-않은-것)을 먼저 읽어 주세요.

---

## 목차

- [왜 만드나](#왜-만드나)
- [특징](#특징)
- [이미지](#이미지)
- [빠른 시작](#빠른-시작)
- [서버 사용](#서버-사용)
- [설정](#설정)
- [부팅 로그 읽기](#부팅-로그-읽기)
- [하드웨어 없이 시험하기](#하드웨어-없이-시험하기)
- [측정값](#측정값)
- [보안](#보안)
- [아직 확인하지 않은 것](#아직-확인하지-않은-것)
- [저장소 구성](#저장소-구성)
- [로드맵](#로드맵)
- [기여하기](#기여하기)
- [라이선스와 외부 소프트웨어](#라이선스와-외부-소프트웨어)

## 왜 만드나

지금 로컬 모델을 쓰려면 운영체제, GPU 드라이버, 런타임, 서버를 설치하고 계속 손봐야 합니다. aiboot은 반대로
모델 서버를 **가전제품처럼** 다룹니다.

- **설치가 없습니다.** PC의 디스크에는 아무것도 쓰지 않습니다. USB를 빼면 PC는 원래 그대로입니다.
- **데이터가 밖으로 나가지 않습니다.** 질문과 답이 그 PC 안에서만 오갑니다.
- **켤 때마다 같은 상태로 시작합니다.** 시스템은 RAM에서 돌고, 부팅할 때마다 이미지에서 새로 만들어집니다.
  업데이트는 이미지를 바꾸는 것으로 끝납니다.
- **클라이언트 설정은 하나면 됩니다.** 모든 대상이 같은 포트에서 같은 API로 답하고 모델 이름 규칙도
  같습니다([docs/contract.md](docs/contract.md)).

## 특징

- **이미지 네 가지를 한 저장소에서 만듭니다.**
  - 작은 Buildroot 이미지 두 가지: AMD 전용, AMD + 엔비디아.
  - Ubuntu 커널 RAM 부팅 이미지 두 가지: 엔비디아 전용, 그리고 부팅할 때 PCI 제조사 번호로 엔비디아·AMD·인텔·CPU 중 하나를 고르는 통합 이미지.
- **제조사가 달라도 엔진은 하나입니다.** llama.cpp의 Vulkan 백엔드를 RADV(AMD), ANV(인텔), 엔비디아 Vulkan
  드라이버 위에서 씁니다. RTX 5070 Ti에서 이 Vulkan 백엔드는 같은 llama.cpp의 CUDA 백엔드와 비슷한 속도를 냈습니다(Windows에서 측정).
- **실제 PC를 염두에 두고 만들었습니다.**
  - 유선 랜 드라이버(Realtek r8169·r8152, Intel igc·e1000e·igb)와 Realtek 펌웨어를 넣었습니다.
  - 링크가 올라오기를 기다렸다가, 꽂힌 포트 어디서든 DHCP로 주소를 받습니다.
  - USB나 NVMe 파티션에서 모델을 읽습니다. 모델이 없는 디스크(같은 PC의 Windows 디스크 등)는 건드리지 않습니다.
- **증거를 남기도록 설계했습니다.**
  - 부팅 단계마다 `[aiboot] … key=value` 줄을 콘솔에 찍고, 서버 로그를 남깁니다.
  - `aicollect=1`을 주면 진단 보고서 전체가 화면에 나옵니다.
  - 그래서 화면 사진 한 장으로 GPU를 정말 썼는지 판단할 수 있습니다.
- **어디서나 고칠 수 있는 설정 파일이 있습니다.** USB의 FAT 파티션에 있는 `aiboot.txt`를 메모장으로 열어
  API 키, 문맥 길이, 진단 옵션을 정합니다.
- **API 키는 파일로 받습니다.** 키는 콘솔에 찍히지 않고, 서버의 프로세스 인자에도 나타나지 않습니다.
- **명령은 하나입니다.** `./aiboot`이 빌드 환경 점검, 빌드, QEMU 시나리오 시험, USB 이미지 파일 생성을 모두
  합니다. 장치에는 절대 쓰지 않습니다.
- **재현됩니다.** 빈 작업 폴더와 새로 받은 저장소에서 `./aiboot`만으로 다시 빌드하고 다시 시험하는 데
  54분이 걸렸습니다(16스레드, 6GB 빌드 VM).

## 이미지

| 대상 | 기반 | GPU 경로 | 이미지 크기(모델 제외) | QEMU 시작 → `/health` | 최소 RAM |
|---|---|---|---|---|---|
| `amd` | Buildroot 2026.08.2, Linux 7.1.13 | amdgpu(내장) + Mesa RADV | 커널 18MB + rootfs 22.5MB, 또는 EFI 파일 하나 64MB | 2.1~3.4초 | **768MB** |
| `all` | `amd`와 같음 | + 인텔(i915/xe + Mesa ANV) + 이 커널에 맞춰 **직접 빌드한** 엔비디아 공개 모듈 615.71.09. 엔비디아 Vulkan ICD는 USB에 넣은 엔비디아 드라이버 패키지에서 읽음 | 커널 18MB + rootfs 139MB(인텔 추가 전) | 2.1~8.7초 | **1.5GB** |
| `nvidia` | Ubuntu 26.04 커널 7.0(서명됨), RAM 부팅 | 엔비디아 공개 모듈 + Vulkan ICD(OpenCuda 엔진은 선택) | zstd 약 160MB + 내장 모델 | 4.0~6.4초 | 3GB |
| `unified` | Ubuntu 26.04 커널 7.0, RAM 부팅 | 부팅할 때 엔비디아·AMD(RADV)·인텔(ANV) 중 선택, 없으면 CPU | zstd 약 260MB + 내장 모델 | 4.2~13.7초 | 4GB |

최소 RAM은 Qwen3-0.6B Q8_0으로 잰 값입니다. Buildroot 이미지는 모델을 파티션에서 읽습니다. RAM 부팅
이미지는 모델을 initramfs에 넣어 두되, 모델이 든 파티션이 있으면 그쪽을 씁니다.

- **macOS:** Apple Silicon Mac은 이 이미지로 부팅하지 않습니다. 대신 [`hosts/macos`](hosts/macos/README.md)가
  `llama-server`(Metal)를 launchd 사용자 에이전트로 띄워 같은 API를 제공합니다.
- **어떤 PC에 어떤 이미지를 쓰나:**
  - AMD Radeon PC(Radeon 780M 같은 내장 그래픽 포함): `amd`
  - AMD, 인텔, 엔비디아 중 무엇이든, 또는 GPU를 미리 알 수 없으면: `all`(엔비디아는 엔비디아 드라이버 패키지를 USB에
    함께 복사. [Buildroot README](images/amd-buildroot/README.md) 참고)
  - 엔비디아 파일을 이미지 안에 넣은 개인용: `unified`, 또는 `all`에 `AIBOOT_NV_BAKE=1`

## 빠른 시작

### 1. 빌드 환경

KVM이 되는 x86-64 리눅스가 필요합니다. Ubuntu 26.04와 Windows 11의 WSL2에서 확인했습니다.

```sh
sudo apt install build-essential git curl wget rsync bc unzip file cpio perl python3 flex bison \
  libelf-dev libssl-dev libncurses-dev cmake zstd libvulkan-dev glslc spirv-headers \
  qemu-system-x86 ovmf gdisk mtools dosfstools e2fsprogs grub-efi-amd64-bin
git clone https://github.com/ailab-kr/aiboot && cd aiboot
./aiboot doctor        # 빠진 것 확인: 도구, KVM, RAM, 디스크 여유, WSL 관련 사항
```

- **디스크:** Buildroot 작업 폴더에 약 17GB, RAM 부팅 이미지에 약 8GB가 필요합니다.
- **메모리:** 빌드는 RAM 1.5GB마다 작업 1개로 동시 작업 수를 제한합니다. 바꾸려면 `AIBOOT_JOBS`를 씁니다.
- **WSL2:** 가상 디스크는 Windows 드라이브에서 커지기만 하고 저절로 줄지 않습니다. WSL 안의 `df`가 아니라
  Windows 드라이브의 여유 공간을 보세요.

### 2. 빌드와 시험

```sh
./aiboot build amd     # 또는 all, nvidia, unified   (Buildroot 첫 빌드 약 35분)
./aiboot test  amd     # QEMU에서 모든 시나리오로 부팅해 표로 출력
```

### 3. USB 이미지 만들고 확인하기

```sh
./aiboot usb amd aiboot-amd.img Qwen3-4B-Q4_K_M.gguf   # "파일": GPT, FAT32 ESP + ext4 모델 파티션
./aiboot boot-usb aiboot-amd.img                        # UEFI 펌웨어(OVMF)가 이 파일을 USB로 부팅
```

`./aiboot usb`는 파일만 만들고, 장치 경로를 주면 거부합니다. `./aiboot usb amd|all OUT.img none`은 공개용
형태입니다. 모델 없이 FAT32 `AIBOOT` 파티션을 만들어, 사용자가 어느 OS에서든 모델을 복사합니다.
`./aiboot legal amd|all`은 그런 이미지와 함께 공개할 소스 묶음을 만듭니다(Buildroot legal-info, 외부 툴체인의
glibc·GCC 런타임 소스, Buildroot 자체, aiboot 커밋).

### 4. USB에 쓰고 부팅하기

1. **이미지 파일을 USB에 씁니다.** USB 내용이 지워집니다. Rufus, balenaEtcher, `dd` 같은 도구를 쓰고, 쓰기 전에 장치를 두 번 확인하세요.
2. **Secure Boot를 끕니다.** 부트로더와 EFI 파일이 서명되지 않았습니다.
3. **랜 케이블을 꽂습니다.** 유선만 지원합니다.
4. **부팅 메뉴에서 이번 한 번만 USB를 고릅니다.** 부팅 순서는 바꾸지 마세요. 그래야 다음 부팅 때 원래 OS로 돌아옵니다.
5. **화면을 봅니다.** `[aiboot]` 줄을 확인하고([부팅 로그 읽기](#부팅-로그-읽기)), `net` 줄에 나온 주소로 접속합니다.

처음 부팅하는 날 무엇을 사진으로 남길지까지 담은 절차는
[docs/hardware-boot-checklist.ko.md](docs/hardware-boot-checklist.ko.md)에 있습니다.

**모델 선택:** 한국어 점검 질문을 맞힌 가장 작은 모델은 Qwen3-4B Q4_K_M이었습니다. Qwen3-0.6B는 시험용으로만 씁니다.

## 서버 사용

OpenAI 호환 클라이언트라면 무엇이든 쓸 수 있습니다. 모델 id는 모델 파일 이름에서 `.gguf`를 뺀 것입니다.

```sh
curl http://<PC 주소>:8080/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "model": "Qwen3-4B-Q4_K_M",
  "messages": [{"role": "user", "content": "대한민국의 수도는 어디인가요?"}]
}'
```

```python
from openai import OpenAI
client = OpenAI(base_url="http://<PC 주소>:8080/v1", api_key="<키, 키가 없으면 아무 값>")
print(client.chat.completions.create(model="Qwen3-4B-Q4_K_M",
      messages=[{"role": "user", "content": "안녕하세요"}]).choices[0].message.content)
```

[`tools/smoke.py`](tools/smoke.py)는 명령 하나로 어느 대상이든 점검합니다. `/health`, 모델 목록, 대화 한 번,
문맥 길이, 속도를 보고합니다.

```sh
python3 tools/smoke.py --url http://<PC 주소>:8080 --wait 120 --ko --json
```

## 설정

설정은 `이름=값` 형태의 낱말입니다. 커널 명령줄이나 USB의 FAT 파티션에 있는 **`aiboot.txt`**에서 읽습니다.
`aiboot.txt`는 Windows, macOS, 리눅스 어디서든 고칠 수 있습니다. 두 곳에 같은 설정이 있으면 커널 인자가
우선합니다. AMD EFI 파일은 커널 인자를 받지 않으므로 `aiboot.txt`로 설정합니다.

| 설정 | 효과 |
|---|---|
| `aikey=<키>` | 이 API 키를 요구합니다. 모델 옆에 `aikey` 파일이 있으면 그 파일이 우선합니다. |
| `aictx=<토큰 수>` | 문맥 길이(기본 4096) |
| `aiforce=cpu` | GPU가 있어도 CPU로 돌립니다. |
| `aiforce=lvp` | Mesa 소프트웨어 Vulkan 드라이버를 씁니다(`unified`만, 시험용). |
| `aiengine=opencuda` | 엔비디아에서, 이미지에 들어 있으면 [OpenCuda](https://github.com/ailab-kr/opencuda)로 빌드한 서버를 씁니다. |
| `aicollect=1` | 서버가 뜨면 진단 보고서를 콘솔에 찍습니다. |
| `aishell=1` | 진단용 root 셸을 화면에 엽니다. **화면 앞의 누구나 root가 됩니다.** |
| `aigpu=nvidia\|amd\|intel\|none` | PCI 장치와 관계없이 그 제조사 경로를 탑니다(시험용). |

**모델:** 처음 찾은 `*.gguf` 파일을 씁니다.
- `.gguf`가 든 파티션이 이미지에 넣어 둔 모델보다 우선합니다.
- USB는 인식되는 동안 최대 15초 기다립니다.

## 부팅 로그 읽기

단계마다 화면과 직렬 포트에 한 줄씩 찍힙니다.

```
[aiboot] 1.15s userspace
[aiboot] 1.15s gpu vendor=amd id=1002:15bf
[aiboot] 1.16s driver ok=1 loaded=none render=renderD128 builtin=amdgpu
[aiboot] 1.29s net ip=192.168.0.23 dhcp=ok if=eth0 ifaces=eth0,eth1 link=eth0
[aiboot] 2.43s settings file=aiboot.txt dev=/dev/sda1 words=1
[aiboot] 2.43s model file=Qwen3-4B-Q4_K_M.gguf from=disk dev=/dev/sda2
[aiboot] 2.64s server engine=vulkan port=8080 auth=file pid=266 log=/var/log/llama-server.log
[aiboot] 11.7s llama ... using device Vulkan0 (<GPU 이름>) ...
[aiboot] 11.7s llama ... offloaded 37/37 layers to GPU
[aiboot] 11.7s ready ok=1 after=9s
```

위는 예시입니다. 장치 번호, GPU 이름, 층 수는 PC와 모델에 따라 다릅니다.

Buildroot 이미지(`amd`, `all`)에서는 다음이 더 나옵니다.
- `userspace` 줄에 이미지를 만든 aiboot 버전(`version=`)이 찍힙니다.
- 서버가 응답하면 접속 주소, 모델, API 키가 필요한지를 상자로 보여 줍니다.
- 무언가 빠졌으면 `hint` 줄이 할 일을 알려 줍니다. USB에 `.gguf`가 없을 때, 케이블이 없거나 DHCP 응답이 없을 때,
  엔비디아 드라이버 패키지가 없거나 버전이 다를 때, GPU가 있는데 쓰이지 않을 때입니다.
- `llama-server`가 종료되면 한 번 다시 띄웁니다(`server exited ... restart=1`). 두 번째 종료는 알리기만 하고
  그대로 둡니다. 반복되는 충돌은 다시 띄워도 계속 반복되기 때문입니다.

아래 세 가지가 모두 맞을 때만 **"GPU로 돈다"**고 판단합니다.
1. `using device Vulkan0` 줄에 `llvmpipe`가 아닌 실제 GPU 이름이 나온다.
2. `offloaded N/N layers`의 앞뒤 숫자가 같다.
3. 생성 속도가 같은 PC의 CPU 수치보다 뚜렷이 빠르다.

## 하드웨어 없이 시험하기

`./aiboot test <대상>`은 [`images/common/test_matrix.sh`](images/common/README.md)를 실행합니다. 시나리오마다
QEMU/KVM에서 이미지를 한 번씩 부팅해 두 가지를 확인합니다. `smoke.py`가 기대한 결과를 내는지, 그리고 기대한
`[aiboot]` 줄이 콘솔에 나오는지입니다. 키를 쓰는 시나리오에서는 키가 콘솔 어디에도 나오지 않는지도 확인합니다.

| 시나리오 | 확인하는 것 |
|---|---|
| `none`, `vga` | 화면 장치 없음 / 알 수 없는 제조사: CPU로 대신 실행 |
| `amd-ati` | QEMU의 `ati-vga`는 실제 AMD PCI 제조사 번호를 가짐: AMD 감지와 드라이버 적재 |
| `intel`, `nvidia` | `aigpu=` 시험용 인자로 인텔·엔비디아 경로 확인(`nvidia.ko`는 적재된 뒤 GPU가 없어 ENODEV로 물러남) |
| `lavapipe` | 소프트웨어 GPU에서 Vulkan 경로 전체: `offloaded 29/29 layers to GPU` |
| `cpu-ctx`, `key`, `nokey`, `collect` | CPU 모드, 문맥 길이, API 키 허용·거부, 진단 보고서 |
| `usb-disk`, `nvme-disk`, `foreign-disk` | USB·NVMe 디스크의 모델, 모델 없는 디스크 무시 |
| `nic-e1000e`, `nic-igb` | 실제 Intel 랜 드라이버, 링크 대기, DHCP |
| `settings-file` | FAT 파티션의 `aiboot.txt` |

최근 결과(2026-11-28):

| 대상 | 기대대로 나온 시나리오 |
|---|---|
| `amd` | 15 / 15 |
| `all` | 15 / 15 |
| `nvidia` | 15 / 15 |
| `unified` | 16 / 16 |

이미지가 지원하지 않는 시나리오는 건너뜀으로 표시합니다(예: 소프트웨어 Vulkan이 없는 이미지의 `lavapipe`).

## 측정값

아래는 일부 수치이고, 각 수치의 조건은 [docs/results/](docs/results/2026-11-28.md)에 있습니다.

| 하드웨어 | 엔진 | 모델 | 생성 속도 |
|---|---|---|---|
| Radeon 780M (Ryzen 7 H 255), Windows | llama.cpp Vulkan | Qwen3-4B Q4_K_M | 29.0 tok/s (CPU 21.8) |
| Radeon 780M, Windows | llama.cpp Vulkan | Qwen3-8B Q4_K_M | 16.6 tok/s (CPU 11.6) |
| RTX 5070 Ti, Windows | llama.cpp Vulkan | Qwen3-4B Q4_K_M | 약 179 tok/s |
| Apple M3, macOS | llama.cpp Metal | Qwen3-0.6B Q8_0 | 111.0 tok/s |

부팅 시간(QEMU/KVM, GPU 없음):

- **UEFI 펌웨어(OVMF)가 USB 장치로 부팅, 파티션에 Qwen3-4B를 넣은 경우:**
  - `amd`: `/health`까지 15.1~20.6초
  - `nvidia`: 27.6~37.3초
  - 실제 USB의 읽기 속도는 재지 않았습니다.
- **QEMU가 커널과 initramfs를 직접 적재한 경우:** `amd` 이미지는 2.1초입니다.

## 보안

aiboot은 믿을 수 있는 네트워크에서 쓰도록 만들었습니다. 다른 곳에서 켜기 전에 아래를 읽어 주세요.

- **네트워크:** 서버는 모든 인터페이스에서 받습니다. 키가 없으면 같은 네트워크의 누구나 쓸 수 있습니다.
  연구실 밖에서는 키를 거세요. 모델 파티션의 `aikey` 파일이나 `aiboot.txt`의 `aikey=`로 겁니다.
- **키:**
  - 키는 콘솔에 찍히지 않습니다. `collect.sh`는 `aikey=<hidden>`으로 가립니다.
  - 커널 인자로 받은 키는 RAM의 0600 파일로 옮겨 `--api-key-file`로 넘깁니다. 그래서 서버의 프로세스 인자에 키가 나타나지 않습니다.
  - USB에 적어 둔 키는 그 USB를 가진 사람이면 누구나 읽을 수 있습니다.
- **셸:**
  - 화면에는 `aishell=1`일 때만 셸이 열립니다.
  - Buildroot 이미지는 **직렬 콘솔**에서 Buildroot 기본값대로 암호 없는 root 로그인이 남아 있습니다. 어떻게 할지 아직 정하지 않았습니다.
- **서명:** 이미지가 서명되지 않아 Secure Boot를 꺼야 합니다.
- **외부 파일:** 제조사 드라이버, 펌웨어, 모델은 이 저장소에 넣지 않습니다. 빌드 스크립트가 받아 옵니다.

## 아직 확인하지 않은 것

- 실제 PC에서 USB로 부팅하는 것.
- 실제 GPU(AMD·엔비디아·인텔)로 추론하는 것. QEMU에서는 모든 서버가 CPU로 대신 돌았습니다. Vulkan 경로는
  Mesa 소프트웨어 Vulkan 드라이버로만 확인했습니다.
- 리눅스에서 엔비디아 Vulkan 드라이버가 동작하는지. Windows에서만 쟀습니다. 엔비디아 사용자 공간 파일 목록도
  실행해서 확인한 것이 아니라 패키지 내용을 보고 정했습니다.
- 실제 랜 카드와 USB. QEMU의 virtio, e1000e, igb, xhci + usb-storage, NVMe 장치로만 시험했습니다.
- Buildroot 이미지의 인텔 그래픽. Buildroot의 인텔 Vulkan 드라이버(ANV)는 호스트용 LLVM을 빌드해야 해서
  아직 넣지 않았습니다. 인텔은 지금 `unified`로만 지원합니다.
- 엔비디아 사용자 공간, 펌웨어, 각 모델의 재배포 조건. 빌드한 이미지는 공개하지 마세요.

## 저장소 구성

| 경로 | 내용 |
|---|---|
| [`aiboot`](aiboot) | 진입점: `doctor`, `build`, `test`, `usb`, `boot-usb` |
| [`images/amd-buildroot/`](images/amd-buildroot/README.md) | Buildroot 외부 트리(`amd`, `all`), 엔비디아 공개 모듈 패키지, 빌드·디스크 스크립트 |
| [`images/common/`](images/common/README.md) | 공통 init, 실기용 부품, QEMU 시나리오 시험, USB 이미지·부팅 스크립트 |
| [`images/nvidia/`](images/nvidia/README.md) | 엔비디아 RAM 부팅 이미지: 드라이버 받기, Vulkan 또는 OpenCuda 서버 |
| [`images/unified/`](images/unified/README.md) | 통합 RAM 부팅 이미지: AMD·인텔 부품, Vulkan 서버 |
| [`hosts/macos/`](hosts/macos/README.md) | macOS에서 launchd 사용자 에이전트로 같은 API 제공 |
| [`tools/`](tools) | `smoke.py`: 모든 대상 공통 점검, `collect.sh`: 부팅 한 번의 증거 |
| [`docs/contract.md`](docs/contract.md) | 모든 대상이 지키는 규약: API, 포트, 부팅 로그, 설정 |
| [`docs/results/`](docs/results/) | 날짜별 측정값과 조건 |
| [`docs/hardware-boot-checklist.ko.md`](docs/hardware-boot-checklist.ko.md) | 실제 PC 첫 부팅 절차 |
| [`site/`](site/index.html) | 소개 페이지(한국어). `.github/workflows/pages.yml`이 GitHub Pages로 배포 |
| [`experiments/llm-asm/`](experiments/llm-asm/README.md) | 운영체제 없이 LLM을 부팅하는 실험 기록 |

## 로드맵

1. **실제 PC에서 첫 부팅.** Radeon 780M부터 하고 다음은 RTX 5070 Ti입니다. 장치 이름 줄, 전체 층 오프로드,
   CPU보다 빠른 속도로 GPU 사용을 증명합니다.
2. **Buildroot 이미지에 인텔(Mesa ANV)을 추가합니다.** 작은 이미지 하나로 세 제조사를 모두 지원하려는 것입니다.
3. **최종 이미지 형태를 정합니다.** 엔비디아 부품을 넣은 Buildroot(`all`)가 Ubuntu 커널 RAM 부팅 이미지보다
   작고 메모리도 적게 쓰는 것으로 보입니다.
4. **실제 운영에 필요한 기능.** 모델 교체, 여러 사용자 동시 접속(`-np`, 문맥 길이와 메모리), 이미지
   업데이트와 되돌리기.
5. **서명된 부팅 체인으로 Secure Boot를 지원합니다.**
6. **재배포 조건을 검토합니다.** 완성된 이미지를 공개하려면 필요합니다.

## 기여하기

이슈와 풀 리퀘스트를 환영합니다. 이 프로젝트는 몇 가지 규칙을 지킵니다.

- **재고 나서 씁니다.** 모든 수치에는 조건을 붙입니다. 확인하지 않은 것은 "아직 확인하지 않은 것"에 적습니다.
- **바이너리는 저장소에 넣지 않습니다.** 모델 가중치, 제조사 드라이버, 펌웨어, 빌드한 이미지가 해당합니다.
  스크립트가 받아 옵니다.
- **PC 경로, 계정 이름, 고객 이름은 커밋하지 않습니다.**
- **바꾼 이미지의 시나리오 시험을 돌립니다**(`./aiboot test <대상>`). 결과 표를 풀 리퀘스트에 붙여 주세요.
- **코드와 주석은 영어로 씁니다.**

## 라이선스와 외부 소프트웨어

aiboot의 스크립트와 문서는 [Apache License 2.0](LICENSE)을 따릅니다([NOTICE](NOTICE) 참고). 빌드한 이미지에는
빌드할 때 받아 오는, 다른 라이선스의 소프트웨어가 함께 들어갑니다.

- Linux, Buildroot (GPL-2.0)
- Mesa (MIT)
- llama.cpp (MIT)
- 엔비디아 공개 GPU 커널 모듈 (MIT / GPL-2.0)
- BusyBox (GPL-2.0)
- 엔비디아의 독점 사용자 공간 드라이버와 펌웨어
- 사용자가 고른 모델(각자의 라이선스)

빌드한 이미지를 배포하기 전에 이 조건들을 확인하세요.

**관련 프로젝트:**
- [llama.cpp](https://github.com/ggml-org/llama.cpp): 추론 서버
- [Buildroot](https://buildroot.org): 작은 이미지
- [OpenCuda](https://github.com/ailab-kr/opencuda): 엔비디아 선택 엔진
- [llm.asm](https://github.com/alesha-pro/llm.asm): 이 프로젝트를 시작하게 한, 운영체제 없이 도는 실험
