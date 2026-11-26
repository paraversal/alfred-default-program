#!/bin/bash
# Make the app with bundle ID $1 the default for every extension in $extensions.
# Prints one line, which Alfred shows as a notification.

bundle_id="$1"
name="${app_name:-$bundle_id}"

duti=""
for candidate in "$duti_path" /opt/homebrew/bin/duti /usr/local/bin/duti; do
  if [[ -n "$candidate" && -x "$candidate" ]]; then
    duti="$candidate"
    break
  fi
done
if [[ -z "$duti" ]]; then
  echo "duti not found. Install it with: brew install duti"
  exit 0
fi

done_list=()
failed_list=()
reason=""
read -r -a exts <<< "$extensions"

for ext in "${exts[@]}"; do
  if ! output=$("$duti" -s "$bundle_id" ".$ext" all 2>&1); then
    failed_list+=(".$ext")
    reason="$output"
  # duti can exit 0 without the change taking effect, so read it back.
  elif [[ "$("$duti" -x "$ext" 2>/dev/null | tail -n 1 | tr '[:upper:]' '[:lower:]')" != "$(tr '[:upper:]' '[:lower:]' <<< "$bundle_id")" ]]; then
    failed_list+=(".$ext")
    reason="macOS still reports another default (it may be waiting for you to confirm)"
  else
    done_list+=(".$ext")
  fi
done

message=""
if (( ${#done_list[@]} )); then
  message="$name now opens ${done_list[*]}"
fi
if (( ${#failed_list[@]} )); then
  [[ -n "$message" ]] && message+=". "
  message+="Could not change ${failed_list[*]}: $reason"
fi
echo "${message:-No file extension to change}" | tr '\n' ' '
