#!/usr/bin/env bash
#
# Validates agent markdown files:
#   1. YAML frontmatter must exist with name, description, color (ERROR)
#   2. Recommended sections checked but only warned (WARN)
#   3. File must have meaningful content
#
# Usage: ./scripts/lint-agents.sh [file ...]
#   If no files given, scans all agent directories.

set -euo pipefail

# Keep in sync with AGENT_DIRS in scripts/convert.sh
AGENT_DIRS=(
  academic
  design
  engineering
  finance
  game-development
  marketing
  paid-media
  product
  project-management
  sales
  spatial-computing
  specialized
  strategy
  support
  testing
)

REQUIRED_FRONTMATTER=("name" "description" "color")
RECOMMENDED_SECTIONS=("Identity" "Core Mission" "Critical Rules")

errors=0
warnings=0

# YAML parsing needs python3 + PyYAML. Set LINT_REQUIRE_YAML=1 (as CI does) to make
# its absence an error instead of a skipped check.
yaml_available=0
if command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' 2>/dev/null; then
  yaml_available=1
elif [[ "${LINT_REQUIRE_YAML:-0}" == "1" ]]; then
  echo "ERROR python3 with PyYAML is required (LINT_REQUIRE_YAML=1) but not available"
  exit 1
else
  echo "WARN  python3 + PyYAML not available; skipping YAML parse check"
  warnings=$((warnings + 1))
fi

# Prints a one-line parse error and exits non-zero if stdin is not a YAML mapping.
YAML_CHECK='
import sys, yaml
try:
    data = yaml.safe_load(sys.stdin.read())
except yaml.YAMLError as e:
    mark = getattr(e, "problem_mark", None)
    msg = getattr(e, "problem", None) or str(e).splitlines()[0]
    sys.exit(msg + (f" (file line {mark.line + 2})" if mark else ""))
if not isinstance(data, dict):
    sys.exit("frontmatter is not a YAML mapping")
'

lint_file() {
  local file="$1"

  if [[ ! -f "$file" ]]; then
    echo "ERROR $file: not a file or does not exist"
    errors=$((errors + 1))
    return
  fi

  # 1. Check frontmatter delimiters
  local first_line
  first_line=$(head -1 "$file")
  if [[ "$first_line" != "---" ]]; then
    echo "ERROR $file: missing frontmatter opening ---"
    errors=$((errors + 1))
    return
  fi

  # Extract frontmatter (between first and second ---)
  local frontmatter
  frontmatter=$(awk 'NR==1{next} /^---$/{exit} {print}' "$file")

  if [[ -z "$frontmatter" ]]; then
    echo "ERROR $file: empty or malformed frontmatter"
    errors=$((errors + 1))
    return
  fi

  # 2a. Frontmatter must be valid YAML. The field check below only greps for
  #     "key:" prefixes, so it cannot catch e.g. an unquoted ": " inside a value.
  if [[ $yaml_available -eq 1 ]]; then
    local yaml_err
    if ! yaml_err=$(printf '%s\n' "$frontmatter" | python3 -c "$YAML_CHECK" 2>&1); then
      echo "ERROR $file: invalid YAML frontmatter: ${yaml_err}"
      errors=$((errors + 1))
    fi
  fi

  # 2b. Check required frontmatter fields
  for field in "${REQUIRED_FRONTMATTER[@]}"; do
    if ! echo "$frontmatter" | grep -qE "^${field}:"; then
      echo "ERROR $file: missing frontmatter field '${field}'"
      errors=$((errors + 1))
    fi
  done

  # 3. Check recommended sections (warn only)
  local body
  body=$(awk 'BEGIN{n=0} /^---$/{n++; next} n>=2{print}' "$file")

  for section in "${RECOMMENDED_SECTIONS[@]}"; do
    if ! echo "$body" | grep -qi "$section"; then
      echo "WARN  $file: missing recommended section '${section}'"
      warnings=$((warnings + 1))
    fi
  done

  # 4. Check file has meaningful content (awk strips wc's leading whitespace on macOS/BSD)
  local word_count
  word_count=$(echo "$body" | wc -w | awk '{print $1}')
  if [[ "${word_count:-0}" -lt 50 ]]; then
    echo "WARN  $file: body seems very short (< 50 words)"
    warnings=$((warnings + 1))
  fi
}

# Collect files to lint
files=()
if [[ $# -gt 0 ]]; then
  files=("$@")
else
  for dir in "${AGENT_DIRS[@]}"; do
    if [[ -d "$dir" ]]; then
      while IFS= read -r f; do
        files+=("$f")
      done < <(find "$dir" -name "*.md" -type f | sort)
    fi
  done
fi

if [[ ${#files[@]} -eq 0 ]]; then
  echo "No agent files found."
  exit 1
fi

echo "Linting ${#files[@]} agent files..."
echo ""

for file in "${files[@]}"; do
  lint_file "$file"
done

echo ""
echo "Results: ${errors} error(s), ${warnings} warning(s) in ${#files[@]} files."

if [[ $errors -gt 0 ]]; then
  echo "FAILED: fix the errors above before merging."
  exit 1
else
  echo "PASSED"
  exit 0
fi
