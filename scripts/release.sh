#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

usage() {
    cat << 'EOF'
Usage: ./scripts/release.sh <version> [--push] [--dry-run]

Examples:
  ./scripts/release.sh 0.1.0
  ./scripts/release.sh v0.2.0 --push
  ./scripts/release.sh 0.2.0 --dry-run
EOF
}

RAW_VERSION=""
DO_PUSH=0
DRY_RUN=0

for arg in "$@"; do
    case "$arg" in
        --push)
            DO_PUSH=1
            ;;
        --dry-run)
            DRY_RUN=1
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "Unknown option: $arg" >&2
            usage >&2
            exit 1
            ;;
        *)
            if [[ -n "$RAW_VERSION" ]]; then
                echo "Unexpected extra argument: $arg" >&2
                usage >&2
                exit 1
            fi
            RAW_VERSION="$arg"
            ;;
    esac
done

if [[ -z "$RAW_VERSION" ]]; then
    usage >&2
    exit 1
fi

VERSION="${RAW_VERSION#v}"
TAG="v${VERSION}"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "Invalid SemVer version: $RAW_VERSION" >&2
    exit 1
fi

if [[ -n "$(git status --porcelain)" ]]; then
    echo "Working tree is not clean. Please commit or stash changes first." >&2
    git status -s >&2
    exit 1
fi

if git rev-parse "$TAG" >/dev/null 2>&1; then
    echo "Tag $TAG already exists." >&2
    exit 1
fi

CURRENT_VERSION=""
if [[ -f "$REPO_ROOT/VERSION" ]]; then
    CURRENT_VERSION="$(tr -d '[:space:]' < "$REPO_ROOT/VERSION")"
fi

if [[ "$DRY_RUN" == "1" ]]; then
    echo "[dry-run] Would run: (cd macos && swift test)"
    if [[ "$CURRENT_VERSION" != "$VERSION" ]]; then
        echo "[dry-run] Would update VERSION: ${CURRENT_VERSION:-<none>} -> $VERSION"
        echo "[dry-run] Would commit: chore(release): bump version to $TAG"
    else
        echo "[dry-run] VERSION already set to $VERSION (no bump commit needed)"
    fi
    echo "[dry-run] Would create annotated tag: $TAG"
    if [[ "$DO_PUSH" == "1" ]]; then
        echo "[dry-run] Would run: git push origin HEAD && git push origin $TAG"
    else
        echo "[dry-run] Next step: git push origin HEAD && git push origin $TAG"
    fi
    exit 0
fi

echo "Running macOS tests..."
(cd "$REPO_ROOT/macos" && swift test)

if [[ "$CURRENT_VERSION" != "$VERSION" ]]; then
    echo "$VERSION" > "$REPO_ROOT/VERSION"
    git add VERSION
    git commit -m "chore(release): bump version to $TAG"
fi

echo "Creating annotated tag $TAG..."
git tag -a "$TAG" -m "Release $TAG"

if [[ "$DO_PUSH" == "1" ]]; then
    echo "Pushing branch and tag $TAG to origin..."
    git push origin HEAD
    git push origin "$TAG"
else
    echo "Created tag $TAG locally."
    echo "To trigger GitHub Actions release, run:"
    echo "  git push origin HEAD && git push origin $TAG"
fi
