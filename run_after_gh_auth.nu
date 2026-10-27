#!/usr/bin/env nu
# vim: ft=nu:

# Env tokens are hidden so they can't pass for a stored login; a missing gh falls through to the login
let status = try {
  do {
    hide-env -i GH_TOKEN GITHUB_TOKEN
    gh auth status -h github.com | complete
  }
} catch {
  {exit_code: 1}
}

# A token rotated in BWS reaches gh only once the old one is revoked: status then fails and the login runs again
let res = if $status.exit_code == 0 {
  "already logged in to github.com, skipped"
} else {
  # The token is fetched when this runs (BWS_ACCESS_TOKEN comes from scriptEnv), not rendered in:
  # `chezmoi diff` and `apply -v` print a script's rendered text
  try {
    bws secret get 90a30c12-3351-49be-9e4c-b3e400e715ef
    | from json
    | get value
    | gh auth login --with-token -p ssh -h github.com
    | complete
  } catch {|err|
    # Fallback if the command fails to execute at all
    {exit_code: 1, stderr: $err.rendered, stdout: $err.msg}
  }
}

# Use string interpolation for a cleaner log entry
let timestamp = date now | format date "%Y-%m-%dT%H:%M:%S"
let log_entry = $"($timestamp)|INFO|gh_auth.nu|($res)\n"
# Save the log
$log_entry | save --append .config/chezmoi/chezmoi.log
