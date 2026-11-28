# Sourced by make_initramfs.sh (nvidia and unified). Copies what a physical PC needs beyond the GPU into root $R:
# the storage and wired-network drivers that the Ubuntu kernel builds as modules, and Realtek NIC firmware.
#   storage: nvme (NVMe disks), usb-storage + uas (USB sticks; xhci, sd_mod, ext4, vfat are built in),
#            nls_iso8859-1 (without it the Ubuntu kernel cannot mount FAT: its default iocharset is a module)
#   network: r8169 (Realtek 1G/2.5G, also the mini PC's), r8152 (Realtek USB adapters), igc (Intel 2.5G),
#            e1000e (Intel 1G on-board), igb (Intel 1G server); virtio_net is built in
# Order files /etc/storage.order and /etc/net.order list the modules in load order for ../common/init.
HW_STORAGE="nvme usb-storage uas nls_iso8859-1"   # nls_iso8859-1: vfat's default iocharset (aiboot.txt on the ESP)
HW_NET="r8169 r8152 igc e1000e igb"
hw_parts() {  # needs $WORK/base (fetch_base.sh) and $R
  local KV=$UBUNTU_KERNEL MD="$R/lib/modules/$UBUNTU_KERNEL" grp m mod f b
  mkdir -p "$MD" "$R/etc" "$R/lib/firmware"
  /usr/sbin/depmod -b "$WORK/base/usr" "$KV"
  for grp in storage net; do
    : > "$R/etc/$grp.order"
    if [ $grp = storage ]; then m=$HW_STORAGE; else m=$HW_NET; fi
    for mod in $m; do
      for f in $(/usr/sbin/modprobe -d "$WORK/base/usr" -S "$KV" --show-depends "$mod" | awk '/^insmod/{print $2}'); do
        b=$(basename "$f" .zst); [ -e "$MD/$b" ] || zstd -dq "$f" -o "$MD/$b"
        grep -qx "/lib/modules/$KV/$b" "$R/etc/$grp.order" || echo "/lib/modules/$KV/$b" >> "$R/etc/$grp.order"
      done
    done
  done
  # Realtek NIC firmware (rtl_nic), kept zstd-compressed: the Ubuntu kernel loads compressed firmware
  if [ -d "$WORK/base/usr/lib/firmware/rtl_nic" ]; then cp -r "$WORK/base/usr/lib/firmware/rtl_nic" "$R/lib/firmware/"; fi
  echo "hw parts: storage $(wc -l < "$R/etc/storage.order") modules, net $(wc -l < "$R/etc/net.order") modules," \
       "rtl_nic $(du -sh "$R/lib/firmware/rtl_nic" 2>/dev/null | cut -f1)"
}
