#!/usr/bin/env bash
# Generates the standard Flutter Android scaffolding (Gradle files, launcher
# icons, styles) around the files in this repo. Existing files are kept, so
# the widget, manifest and MainActivity in android/ are not overwritten.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter create \
  --org com.voicehelper \
  --project-name voice_assistant \
  --platforms=android \
  .

# The generated counter-app test doesn't apply to this app.
rm -rf test
