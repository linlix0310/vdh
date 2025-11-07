#!/usr/bin/env bash
set -euo pipefail

DEV="/dev/vdb"
PART="${DEV}1"
MNT="/mnt/movies"
LABEL="movies"
FSTYPE="ext4"

sudo apt update
sudo apt install -y parted

need_root() { [ "$EUID" -eq 0 ] || { echo "请用 root 执行（sudo）。"; exit 1; }; }
confirm_dev() {
  lsblk -dn -o NAME | grep -qx "$(basename "$DEV")" || { echo "未发现 $DEV"; exit 1; }
}

create_part_if_missing() {
  if [ ! -b "$PART" ]; then
    echo "[i] 为 $DEV 创建 GPT 与单一分区..."
    parted -s "$DEV" mklabel gpt
    parted -s "$DEV" mkpart primary "$FSTYPE" 0% 100%
    partprobe "$DEV" || true
    # 等待内核识别新分区
    for i in {1..10}; do [ -b "$PART" ] && break || sleep 0.5; done
  else
    echo "[i] 检测到已有分区 $PART"
  fi
}

mkfs_if_needed() {
  curfs=$(blkid -o value -s TYPE "$PART" || true)
  if [ -z "${curfs:-}" ]; then
    echo "[i] 格式化 $PART 为 $FSTYPE（会清空数据）..."
    mkfs.ext4 -F -L "$LABEL" "$PART"
  else
    echo "[i] $PART 已有文件系统：$curfs（不会重格式化）"
  fi
}

ensure_mountpoint() { mkdir -p "$MNT"; }

update_fstab_and_mount() {
  UUID=$(blkid -s UUID -o value "$PART")
  LINE="UUID=$UUID  $MNT  $FSTYPE  defaults,nofail,x-systemd.device-timeout=10  0  2"

  # 备份 fstab
  cp -an /etc/fstab /etc/fstab.bak.$(date +%F-%H%M%S)

  # 如果已存在相同 UUID 的条目，先删除再写入（防重复）
  grep -q "$UUID" /etc/fstab && sed -i "\|$UUID|d" /etc/fstab
  echo "$LINE" >> /etc/fstab

  echo "[i] 执行 mount -a ..."
  mount -a

  echo "[✔] 已挂载："
  findmnt -no TARGET,SOURCE,FSTYPE "$MNT"
}

main() {
  need_root
  confirm_dev
  create_part_if_missing
  mkfs_if_needed
  ensure_mountpoint
  update_fstab_and_mount
}
main "$@"
