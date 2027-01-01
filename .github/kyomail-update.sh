#!/usr/bin/env bash
set -euo pipefail
read -r current base < .github/kyomail-version
latest=$(gh api repos/maillab/cloud-mail/releases/latest --jq '.tag_name')
echo "Kyomail $current / upstream $latest"
[[ "$latest" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
if [[ "$current" == "$latest" ]]; then exit 0; fi
stop() { echo "::error::Manual review required for $latest ($1). Production unchanged."; exit 1; }
[[ "${current%.*}" == "${latest%.*}" ]] || stop 'major/minor upgrade'
[[ $(printf '%s\n' "$current" "$latest" | sort -V | tail -1) == "$latest" ]] || stop 'downgrade'
git fetch --no-tags --depth=1 https://github.com/maillab/cloud-mail.git "$base" "refs/tags/$latest:refs/tags/$latest"
next=$(git rev-parse "$latest^{commit}")
git diff --quiet "$base" "$next" -- mail-worker/src/{init,entity,infra,service/setting-service.js,const/constant.js} 'mail-worker/wrangler*' ':(glob)**/*.sql' ':(glob)**/migrations/**' mail-vue/public/kyomail-envelope.png || stop 'storage, migration or configuration changed'
git diff --binary "$base" "$next" -- mail-worker mail-vue | git apply --cached --allow-empty || stop 'local conflict'
for path in mail-vue/index.html mail-vue/vite.config.js; do
  git show ":$path" | grep -F 'kyomail-envelope.png' >/dev/null || stop 'icon missing'
done
printf '%s %s\n' "$latest" "$next" > .github/kyomail-version
git add .github/kyomail-version
tree=$(git write-tree)
if [[ -n "${APPROVED_TREE:-}" ]]; then
  [[ "$tree" == "$APPROVED_TREE" ]] || stop 'build mismatch'
  git -c user.name=github-actions[bot] -c user.email=41898282+github-actions[bot]@users.noreply.github.com commit -m "Update Kyomail to Cloud Mail $latest"
  git push origin HEAD:main
else
  echo "tree=$tree" >> "$GITHUB_OUTPUT"
  git checkout-index -af
fi
