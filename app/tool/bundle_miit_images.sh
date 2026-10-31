#!/bin/zsh
set -e
cd "$(dirname "$0")/.."
mkdir -p assets/miit
if [[ -d ../data/images/miit ]]; then
  find ../data/images/miit -maxdepth 1 -type f -name '*.jpg' -exec cp {} assets/miit/ \;
fi
count=$(find assets/miit -maxdepth 1 -type f -name '*.jpg' | wc -l | tr -d ' ')
echo "工信部图片已打包: ${count} 张"
