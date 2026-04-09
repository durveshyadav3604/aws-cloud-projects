#!/bin/bash

# =====================================
# Redirect ALL output to log immediately
# =====================================
exec > /var/log/userdata.log 2>&1

set -e
set -x

# Log the exact line if anything fails
trap 'echo "===== SCRIPT FAILED at line $LINENO: $BASH_COMMAND =====" >> /var/log/userdata.log' ERR

echo "===== UserData started at $(date) ====="

# =====================================
# Helper: pip install (compatible with old + new pip)
# =====================================
pip_install() {
  if pip3 install --help 2>&1 | grep -q -- '--break-system-packages'; then
    pip3 install "$@" --break-system-packages
  else
    pip3 install "$@"
  fi
}

# =====================================
# System Update
# =====================================
echo "Updating system..."
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get upgrade -y

# =====================================
# Install Base Packages
# =====================================
echo "Installing base packages..."
apt-get install -y \
  curl \
  wget \
  unzip \
  gnupg2 \
  software-properties-common \
  apt-transport-https \
  ca-certificates \
  lsb-release \
  python3 \
  python3-pip \
  python3-venv

# =====================================
# Install Ansible
# =====================================
echo "Installing Ansible..."
pip_install ansible

export PATH="$PATH:/usr/local/bin:$HOME/.local/bin"
hash -r

ansible --version
ansible-galaxy collection install amazon.aws

# =====================================
# Install Docker
# =====================================
echo "Installing Docker..."
mkdir -p /etc/apt/keyrings
chmod 755 /etc/apt/keyrings

curl -fsSL https://download.docker.com/linux/ubuntu/gpg | \
  gpg --dearmor -o /etc/apt/keyrings/docker.gpg

echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
  https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | \
  tee /etc/apt/sources.list.d/docker.list > /dev/null

apt-get update
apt-get install -y \
  docker-ce \
  docker-ce-cli \
  containerd.io \
  docker-buildx-plugin \
  docker-compose-plugin

systemctl enable docker
systemctl start docker
usermod -aG docker ubuntu

docker --version

# =====================================
# Install AWS CLI v2
# =====================================
echo "Installing AWS CLI..."
cd /tmp
curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o awscliv2.zip
unzip -q awscliv2.zip
./aws/install --update
aws --version

# =====================================
# Install AWS Session Manager Plugin
# =====================================
echo "Installing AWS Session Manager Plugin..."
cd /tmp
curl -fsSL "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/ubuntu_64bit/session-manager-plugin.deb" \
  -o session-manager-plugin.deb
dpkg -i session-manager-plugin.deb
session-manager-plugin --version

# =====================================
# Install Java 21
# =====================================
echo "Installing Java 21..."
apt-get install -y openjdk-21-jdk fontconfig
java -version

# =====================================
# Install Jenkins (2026 key + dearmor)
# =====================================
echo "Installing Jenkins..."

mkdir -p /etc/apt/keyrings

curl -fsSL https://pkg.jenkins.io/debian/jenkins.io-2026.key | \
  gpg --dearmor -o /etc/apt/keyrings/jenkins.gpg

chmod 644 /etc/apt/keyrings/jenkins.gpg

echo "deb [signed-by=/etc/apt/keyrings/jenkins.gpg] \
  https://pkg.jenkins.io/debian binary/" | \
  tee /etc/apt/sources.list.d/jenkins.list > /dev/null

apt-get update -o Acquire::Retries=3
apt-get install -y jenkins

# Stop Jenkins — must mount EBS BEFORE it starts writing data
echo "Stopping Jenkins before EBS mount..."
systemctl stop jenkins
sleep 3

# =====================================
# Auto-detect & Mount EBS Volume
# =====================================
echo "Detecting EBS volume..."
JENKINS_HOME="/var/lib/jenkins"

ROOT_DEVICE=$(lsblk -no pkname "$(findmnt -n -o SOURCE /)")
echo "Root device: /dev/$ROOT_DEVICE"

EBS_DEVICE=$(lsblk -dpno NAME,TYPE | awk '$2=="disk" {print $1}' | grep -v "^/dev/$ROOT_DEVICE$" | head -1)

if [ -z "$EBS_DEVICE" ]; then
  EBS_DEVICE=$(lsblk -dpno NAME,TYPE | awk '$2=="disk" {print $1}' | grep -v "$ROOT_DEVICE" | head -1)
fi

echo "EBS data device detected: $EBS_DEVICE"

if [ -z "$EBS_DEVICE" ]; then
  echo "WARNING: No EBS data volume detected — Jenkins will use root disk (data will NOT persist)."
else
  if ! blkid "$EBS_DEVICE" > /dev/null 2>&1; then
    echo "New EBS volume — formatting as ext4..."
    mkfs.ext4 -F "$EBS_DEVICE"
  else
    echo "EBS already has a filesystem — skipping format."
  fi

  echo "Backing up default Jenkins files from root disk..."
  mkdir -p /tmp/jenkins-default-backup
  cp -a "$JENKINS_HOME"/. /tmp/jenkins-default-backup/ 2>/dev/null || true

  echo "Mounting $EBS_DEVICE to $JENKINS_HOME..."
  mount "$EBS_DEVICE" "$JENKINS_HOME"

  if [ -z "$(ls -A "$JENKINS_HOME")" ]; then
    echo "Empty EBS — seeding with default Jenkins files..."
    cp -a /tmp/jenkins-default-backup/. "$JENKINS_HOME"/
  else
    echo "EBS has existing Jenkins data — skipping seed."
  fi

  chown -R jenkins:jenkins "$JENKINS_HOME"

  EBS_UUID=$(blkid -s UUID -o value "$EBS_DEVICE")
  if ! grep -q "$EBS_UUID" /etc/fstab; then
    echo "UUID=$EBS_UUID $JENKINS_HOME ext4 defaults,nofail 0 2" >> /etc/fstab
    echo "fstab updated with UUID=$EBS_UUID"
  fi

  echo "EBS mount complete: $EBS_DEVICE -> $JENKINS_HOME"
fi

# =====================================
# Start Jenkins (now on EBS)
# =====================================
echo "Starting Jenkins..."
usermod -aG docker jenkins
systemctl enable jenkins
systemctl start jenkins

echo "Waiting for Jenkins to start (up to 2.5 min)..."
for i in {1..30}; do
  if [ -f /var/lib/jenkins/secrets/initialAdminPassword ]; then
    echo "Jenkins is up! (took ~$((i * 5)) seconds)"
    break
  fi
  echo "Waiting... ($i/30)"
  sleep 5
done

systemctl status jenkins --no-pager || true

# =====================================
# Install Python AWS Libraries
# =====================================
echo "Installing Python AWS libraries..."
pip_install boto3 botocore

# =====================================
# Verify all tools
# =====================================
echo ""
echo "===== Verifying installations ====="
docker --version              || echo "WARN: docker not found"
aws --version                 || echo "WARN: aws cli not found"
java -version                 || echo "WARN: java not found"
ansible --version | head -1   || echo "WARN: ansible not found"
python3 --version             || echo "WARN: python3 not found"
session-manager-plugin --version || echo "WARN: session-manager-plugin not found"

echo ""
echo "===== EBS Mount Status ====="
df -h | grep -E "nvme|xvdf|jenkins" || echo "No EBS mount found (using root disk)"
mount | grep jenkins || echo "Jenkins not on separate mount"
lsblk

echo ""
echo "===== Jenkins Status ====="
systemctl is-active jenkins || echo "Jenkins is NOT active"

echo ""
echo "===== UserData completed at $(date) ====="
echo ""
echo "Jenkins initial admin password:"
cat /var/lib/jenkins/secrets/initialAdminPassword 2>/dev/null || echo "(file not found — Jenkins may still be starting)"
echo ""
echo "Full logs: /var/log/userdata.log"