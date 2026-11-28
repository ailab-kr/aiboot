# 실물 PC 첫 부팅 점검표

지금까지 모든 이미지는 가상 머신에서 CPU로만 돌았다. 이 점검표는 실물 PC에서 처음 부팅하는 날, 필요한
증거를 한 번에 남기기 위한 것이다. 실물에서 아직 한 번도 따라 해 보지 않았으므로 첫 부팅 뒤에 고친다.
가상 머신에서 확인된 범위는 `images/common/README.md`의 시나리오 표에 있다.

사용자 승인 없이 하지 않는 것: 재부팅, BIOS·Secure Boot 변경, USB 쓰기, 내장 디스크 변경.

## 0. 준비 (부팅 전, 원래 OS에서)

- [ ] 대상 PC의 GPU 제조사·모델, RAM, 저장 장치, **유선 랜 칩**을 적는다.
      - 미니 PC(K12) 예: Radeon 780M, RAM 13.8GB, NVMe 512GB, Realtek 2.5GbE 두 포트.
      - 같은 PC에서 확인한 것: Secure Boot 꺼짐, BitLocker 꺼짐, UEFI(AMI) 펌웨어.
- [ ] 이미지 종류와 저장소 커밋을 적는다(`git rev-parse --short HEAD`).
- [ ] USB 이미지 **파일**을 만든다. 스크립트는 파일만 만들고 장치에는 쓰지 않는다.
      - AMD 이미지: `images/amd-buildroot/scripts/make-disks.sh efi` → `efi-disk.img`
        (EFI 파일 하나와 모델 파티션)
      - 통합·엔비디아 이미지: `images/common/make_usb.sh <initrd.zst> <out.img> <model.gguf>`
        (GRUB, 커널, initramfs와 모델 파티션)
      - 모델은 **Qwen3-4B Q4_K_M**을 쓴다. 0.6B는 한국어 질문을 틀린다.
      - 4B를 모델 파티션에 넣은 두 이미지 모두 가상 머신에서 USB로 부팅되는 것을 확인했다
        (`docs/results/2026-11-28.md` 8절).
- [ ] 만든 파일을 `images/common/boot_usb_qemu.sh <파일>`로 한 번 부팅해 본 뒤 USB에 쓴다.
- [ ] USB는 **내용이 지워져도 되는 것**만 쓴다. Rufus, balenaEtcher, `dd` 같은 도구로 쓰고, 쓰기 전에
      장치를 두 번 확인한다.
- [ ] Secure Boot가 켜져 있으면 꺼야 한다(GRUB과 EFI 파일이 서명되지 않았다).
      바꾸기 전 값을 사진으로 남기고, 끝나면 되돌린다.
- [ ] 부팅 순서는 바꾸지 말고 **이번 한 번만** USB로 켠다.
      - 방법 1: 켤 때 부팅 메뉴 키를 누른다. 기종마다 다르니 미리 확인한다.
      - 방법 2: Windows에서 "고급 시작 → UEFI 펌웨어 설정"으로 들어간다.
      - 다음 부팅은 원래 OS로 돌아온다.
- [ ] **유선 랜 케이블을 꽂는다.** 이미지는 유선만 지원하고 Wi-Fi는 쓰지 못한다.
      - 이미지는 링크가 있는 포트를 찾아 DHCP로 주소를 받는다(최대 6~8초 기다림).
      - 들어 있는 드라이버: Realtek r8169와 r8152(USB), Intel igc·e1000e·igb, 그리고 Realtek 펌웨어.
      - 가상 머신에서는 e1000e와 igb로만 확인했다.
- [ ] 이미지는 신뢰하는 네트워크에서만 켠다. 연구실 밖에서는 키를 쓴다. 키는 모델 파티션의 `aikey`
      파일로 넣는다. 부팅 인자 `aikey=`도 되지만 `/proc/cmdline`에 남는다.

## 1. 부팅

- [ ] 전원을 누른 시각과 화면에 첫 `[aiboot]` 줄이 뜬 시각을 적는다.
- [ ] 화면에서 다음 줄이 이 순서대로 나오는지 보고 사진으로 남긴다.

      [aiboot] ...s userspace
      [aiboot] ...s gpu vendor=amd id=1002:15bf          ← 실제 GPU의 제조사와 장치 번호
      [aiboot] ...s driver ok=1 ...                      ← ok=1이면 GPU 장치 파일이 생긴 것
      [aiboot] ...s net ip=192.168.x.x dhcp=ok if=eth0   ← 이 주소로 접속한다
      [aiboot] ...s model file=Qwen3-4B-Q4_K_M.gguf from=disk dev=/dev/sda2
      [aiboot] ...s server engine=vulkan port=8080 auth=...
      [aiboot] ...s llama ... using device Vulkan0 (<GPU 이름>) ...
      [aiboot] ...s llama ... offloaded 37/37 layers to GPU
      [aiboot] ...s ready ok=1

      - 장치 번호 `15bf`와 층 수 `37`은 예시다.
      - AMD 이미지는 커널 기본 인자로, 통합·엔비디아 이미지는 GRUB으로 화면(tty0)과 직렬 포트
        양쪽에 찍게 해 두었다.
      - 실물 화면에 실제로 나오는지는 아직 확인하지 못했다.
- [ ] 멈추면 마지막 줄을 사진으로 남기고 전원을 끈다. 다시 켜면 원래 OS로 돌아온다(이번 한 번만 USB로
      부팅했으므로). 다시 시도하기 전에 원인을 본다.

## 2. GPU를 정말 쓰는가 (가장 중요)

"서버가 떴다"와 "GPU로 돈다"는 다르다. 가상 머신에서는 모두 CPU로 대신 돌았다. 아래 세 가지가 모두
맞아야 "GPU로 돈다"고 적는다.

- [ ] `[aiboot] llama ... using device Vulkan0 (<GPU 이름>)` 줄에 실제 GPU 이름이 나온다
      (`llvmpipe`가 아니어야 한다).
- [ ] `offloaded N/N layers to GPU`가 나오고 두 수가 같다. `Vulkan0 model buffer size`가 모델 크기에
      가깝다.
- [ ] 생성 속도가 같은 PC의 CPU 수치보다 뚜렷이 높다. 비교할 값은 `docs/results/`의 그 PC 수치다.
      - 미니 PC, 4B Q4: CPU 21.8, Vulkan 29.0 tok/s(Windows에서 잰 값)
      - RTX 5070 Ti, 4B Q4: 약 179 tok/s

하나라도 아니면 "서버는 떴으나 GPU 사용은 확인되지 않음"으로 적는다.

## 3. 측정 (다른 PC에서, 접속이 되면)

    python3 tools/smoke.py --url http://<대상 PC 주소>:8080 --wait 120 --ko --json

- [ ] 출력 한 줄을 그대로 보관한다. 키를 쓰면 `--api-key`를 함께 준다.
- [ ] 전원부터 `/health`까지의 시간은 스톱워치로 따로 잰다. `smoke.py`의 시간은 스크립트를 시작한
      때부터다.

## 4. 증거 모으기 (셸 없이)

- [ ] 부팅 인자에 `aicollect=1`을 주면, 서버가 뜬 뒤 수집 보고서가 화면의 `[aiboot] collect begin`과
      `[aiboot] collect end` 사이에 찍힌다. 그 구간 전체를 사진으로 남긴다(여러 장이어도 된다).
      - 키는 `<hidden>`으로 가려진다.
      - 옵션 넣는 곳: USB의 EFI 파티션(FAT)에 있는 `aiboot.txt`. Windows 메모장으로 열어 주석이 아닌
        줄에 `aicollect=1`처럼 적는다. 두 이미지 모두 읽는다(가상 머신에서 확인). 통합·엔비디아는 GRUB 메뉴에서
        `e`를 눌러 linux 줄에 덧붙여도 되고, 그쪽이 우선한다.
- [ ] 화면 셸이 꼭 필요하면 `aishell=1`을 준다. 그러면 화면 앞의 누구나 root가 된다. 셸에서는:

      sh /usr/bin/collect.sh /var/log/llama-server.log

## 5. 끝난 뒤

- [ ] 원래 OS로 부팅되는지 확인한다. BIOS를 바꿨다면 원래 값으로 되돌린다.
- [ ] `docs/results/<날짜>.md`에 적는다: PC, 이미지, 커밋, 위 2절의 세 항목, 측정값, 안 된 것.
- [ ] README의 "아직 확인하지 않은 것"에서 확인된 줄만 지운다. 한 대에서 된 것을 "된다"로 넓혀 쓰지
      않는다(예: "RTX 5070 Ti 한 대에서 Vulkan으로 확인").
