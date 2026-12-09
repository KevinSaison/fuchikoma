#!/usr/bin/env bash
# Stores one benchmark results.json on the bench-results branch.
#
# Usage: store-bench-results.sh RESULTS_JSON
#
# Run it in an empty directory. It clones (or creates) the bench-results
# branch of $BENCH_REMOTE there, checks the document, adds it as
# results/<UTC date>-<commit>.json, rewrites index.json, commits and pushes.
# If GH_TOKEN is set it is used to authenticate the push. Set BENCH_NO_PUSH=1
# to stop after the commit.
set -euo pipefail

BRANCH="bench-results"

results="${1:?usage: store-bench-results.sh RESULTS_JSON}"
remote="${BENCH_REMOTE:?set BENCH_REMOTE to the repository URL}"
results="$(realpath "$results")"

# A run that failed, or measured nothing, must not become part of the history.
if ! jq -e '.schema == 1 and (.results | length) > 0 and all(.results[]; has("error") | not)' \
  "$results" > /dev/null; then
  echo "::error::$results is not a complete schema 1 results document" >&2
  exit 1
fi

date="$(jq -r '.environment.date' "$results")"
commit="$(jq -r '.environment.commit' "$results")"
if [[ ! "$date" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]]; then
  echo "::error::unexpected environment.date: $date" >&2
  exit 1
fi
if [[ ! "$commit" =~ ^[0-9a-f]{7,40}$ ]]; then
  echo "::error::environment.commit is not a commit hash: $commit" >&2
  exit 1
fi
name="$(tr -d ':-' <<< "$date")-${commit:0:7}.json"

git init --quiet .
git remote add origin "$remote"
if [[ -n "${GH_TOKEN:-}" ]]; then
  header="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$GH_TOKEN" | base64 -w0)"
  echo "::add-mask::$header"
  git config http.extraheader "$header"
fi
if git ls-remote --exit-code --heads origin "$BRANCH" > /dev/null; then
  git fetch --quiet --depth 1 origin "$BRANCH"
  git checkout --quiet -B "$BRANCH" FETCH_HEAD
else
  git checkout --quiet --orphan "$BRANCH"
fi

mkdir -p results
if [[ -e "results/$name" ]]; then
  echo "::error::results/$name is already stored" >&2
  exit 1
fi
cp "$results" "results/$name"

# The list a static page reads, oldest first. Names sort by date.
(cd results && printf '%s\n' *.json) | jq -R . | jq -s '{schema: 1, files: .}' > index.json

if [[ ! -e README.md ]]; then
  cat > README.md <<'TXT'
# Benchmark results

Data branch, written by the Bench workflow of the main branch. Do not edit it.

- `results/<date>-<commit>.json`: one nightly run. The document is described in
  `bench/README.md` on the main branch.
- `index.json`: the names of those files, oldest first.

The runs come from shared GitHub-hosted machines. They show a trend; they are
not the published comparison.
TXT
fi

git add README.md index.json "results/$name"
git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
  commit --quiet --signoff -m "chore(bench): store results of ${date} at ${commit:0:7}"
if [[ "${BENCH_NO_PUSH:-}" == "1" ]]; then
  echo "stored results/$name (not pushed)"
else
  git push --quiet origin "$BRANCH"
  echo "stored results/$name on $BRANCH"
fi
