#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./scripts/update-library.sh [OPTIONS] [FILE.adz ...]

Unpack one or more .adz adventures, regenerate library.json, and optionally
commit, push, or open a Pull Request.

Options:
  --slug NAME        Custom directory slug (only valid with a single .adz)
  --rebuild          Only regenerate library.json (default if no .adz given)
  --no-pull          Skip 'git pull --ff-only' before updating
  --commit           Stage only updated adventure folder(s) + library.json and commit
  --push             Implies --commit; push current branch to origin
  --pr               Contributor PR mode (implies --commit and --push; creates a
                     feature branch if on main/master and opens/links a GitHub PR)
  -m, --message MSG  Custom commit message
  -h, --help         Show this help message and exit

Examples:
  ./scripts/update-library.sh path/to/my-adventure.adz
  ./scripts/update-library.sh --commit --push *.adz
  ./scripts/update-library.sh --pr path/to/my-adventure.adz
  ./scripts/update-library.sh --rebuild
EOF
}

die() {
  echo "error: $*" >&2
  exit 1
}

find_python() {
  local candidate
  for candidate in python3 python; do
    if command -v "$candidate" >/dev/null 2>&1; then
      if "$candidate" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 10) else 1)' >/dev/null 2>&1; then
        echo "$candidate"
        return 0
      fi
    fi
  done
  die "Python 3.10+ is required (python3 or python not found)."
}

github_compare_url() {
  local remote_url="$1"
  local branch="$2"
  local repo_path=""

  case "$remote_url" in
    https://github.com/*)
      repo_path="${remote_url#https://github.com/}"
      ;;
    http://github.com/*)
      repo_path="${remote_url#http://github.com/}"
      ;;
    git@github.com:*)
      repo_path="${remote_url#git@github.com:}"
      ;;
    ssh://git@github.com/*)
      repo_path="${remote_url#ssh://git@github.com/}"
      ;;
    *)
      return 1
      ;;
  esac

  repo_path="${repo_path%.git}"
  echo "https://github.com/${repo_path}/compare/main...${branch}?expand=1"
}

SLUG=""
REBUILD=0
NO_PULL=0
DO_COMMIT=0
DO_PUSH=0
DO_PR=0
COMMIT_MSG=""
BUNDLES=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --slug)
      [[ $# -ge 2 ]] || die "--slug requires a value"
      SLUG="$2"
      shift 2
      ;;
    --slug=*)
      SLUG="${1#--slug=}"
      shift
      ;;
    --rebuild)
      REBUILD=1
      shift
      ;;
    --no-pull)
      NO_PULL=1
      shift
      ;;
    --commit)
      DO_COMMIT=1
      shift
      ;;
    --push)
      DO_COMMIT=1
      DO_PUSH=1
      shift
      ;;
    --pr)
      DO_COMMIT=1
      DO_PUSH=1
      DO_PR=1
      shift
      ;;
    -m|--message)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      COMMIT_MSG="$2"
      shift 2
      ;;
    --message=*)
      COMMIT_MSG="${1#--message=}"
      shift
      ;;
    --)
      shift
      while [[ $# -gt 0 ]]; do
        BUNDLES+=("$1")
        shift
      done
      ;;
    -*)
      die "unknown option: $1 (use --help for usage)"
      ;;
    *)
      BUNDLES+=("$1")
      shift
      ;;
  esac
done

if [[ -n "$SLUG" && ${#BUNDLES[@]} -ne 1 ]]; then
  die "--slug can only be used with a single .adz file"
fi

if [[ $REBUILD -eq 1 && ${#BUNDLES[@]} -gt 0 ]]; then
  die "--rebuild cannot be combined with .adz files"
fi

PYTHON="$(find_python)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository"

ABS_BUNDLES=()
if [[ ${#BUNDLES[@]} -gt 0 ]]; then
  for bundle in "${BUNDLES[@]}"; do
    [[ -f "$bundle" ]] || die "file not found: $bundle"
    ABS_BUNDLES+=("$("$PYTHON" -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$bundle")")
  done
else
  REBUILD=1
fi

cd "$REPO_ROOT"

if [[ $NO_PULL -eq 0 || $DO_COMMIT -eq 1 || $DO_PUSH -eq 1 || $DO_PR -eq 1 ]]; then
  if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
    die "tracked files have uncommitted changes. Commit, stash, or discard them first (or pass --no-pull without --commit)."
  fi
fi

if [[ $NO_PULL -eq 0 ]]; then
  if git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    echo "Pulling latest changes (fast-forward only)..."
    git pull --ff-only
  else
    echo "info: current branch has no upstream configured; skipping git pull."
  fi
fi

REPORT_FILE="$(mktemp)"
trap 'rm -f "$REPORT_FILE"' EXIT

PY_ARGS=(scripts/add_adventure.py --report-json "$REPORT_FILE")
if [[ $REBUILD -eq 1 ]]; then
  PY_ARGS+=(--rebuild)
fi
if [[ -n "$SLUG" ]]; then
  PY_ARGS+=(--slug "$SLUG")
fi
if [[ ${#ABS_BUNDLES[@]} -gt 0 ]]; then
  PY_ARGS+=("${ABS_BUNDLES[@]}")
fi

"$PYTHON" "${PY_ARGS[@]}"

SLUGS=()
while IFS= read -r line; do
  [[ -n "$line" ]] && SLUGS+=("$line")
done < <("$PYTHON" -c '
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
seen = []
for item in data.get("adventures", []):
    s = item["slug"]
    if s not in seen:
        seen.append(s)
for s in seen:
    print(s)
' "$REPORT_FILE")

if [[ -z "$COMMIT_MSG" ]]; then
  COMMIT_MSG="$("$PYTHON" -c '
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
items = data.get("adventures", [])
if not items:
    print("Rebuild library.json")
elif len(items) == 1:
    it = items[0]
    t, v = it["title"], it["version"]
    if it.get("action") == "added":
        print(f"Add {t} (v{v})")
    else:
        print(f"Update {t} to v{v}")
else:
    parts = []
    for it in items:
        t, v = it["title"], it["version"]
        parts.append(f"{t} v{v}")
    print("Update library (" + ", ".join(parts) + ")")
' "$REPORT_FILE")"
fi

echo ""
echo "Changed files (scoped):"
if [[ ${#SLUGS[@]} -gt 0 ]]; then
  git status --short -- library.json "${SLUGS[@]}"
else
  git status --short -- library.json
fi

if [[ $DO_COMMIT -eq 0 ]]; then
  exit 0
fi

CURRENT_BRANCH="$(git symbolic-ref --short HEAD 2>/dev/null)" || die "HEAD is detached; check out a branch before committing."

if [[ $DO_PR -eq 1 && ( "$CURRENT_BRANCH" == "main" || "$CURRENT_BRANCH" == "master" ) ]]; then
  if [[ ${#SLUGS[@]} -eq 1 ]]; then
    TARGET_BRANCH="adventure/${SLUGS[0]}"
  else
    TARGET_BRANCH="update-library"
  fi
  if git show-ref --verify --quiet "refs/heads/$TARGET_BRANCH"; then
    die "branch '$TARGET_BRANCH' already exists locally. Check it out or delete it first."
  fi
  echo "Creating PR branch: $TARGET_BRANCH"
  git checkout -b "$TARGET_BRANCH"
  CURRENT_BRANCH="$TARGET_BRANCH"
fi

if [[ ${#SLUGS[@]} -gt 0 ]]; then
  git add -- library.json "${SLUGS[@]}"
else
  git add -- library.json
fi

if git diff --cached --quiet; then
  echo "No changes to commit."
  exit 0
fi

git commit -m "$COMMIT_MSG"

if [[ $DO_PUSH -eq 1 ]]; then
  git push -u origin "$CURRENT_BRANCH"
fi

if [[ $DO_PR -eq 1 ]]; then
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    gh pr create --fill
  else
    ORIGIN_URL="$(git remote get-url origin 2>/dev/null || true)"
    echo ""
    if COMPARE_URL="$(github_compare_url "$ORIGIN_URL" "$CURRENT_BRANCH")"; then
      echo "Open your Pull Request here:"
      echo "  $COMPARE_URL"
    else
      echo "Push complete. Open a Pull Request from branch '$CURRENT_BRANCH' on GitHub."
    fi
  fi
fi
