#!/bin/bash
# Local (Teon) addition: SWIFT_EXEC wrapper used by scripts/build-spm-app.sh.
# SwiftPM 6.3 regenerates resource_bundle_accessor.swift (with the absolute .build
# bundle path) right before compiling it, which undoes the app-relative patch.
# Patch each generated accessor again just before swiftc reads it, then compile.
real="$(xcrun --find swiftc 2>/dev/null || command -v swiftc)"
patch_file() {
  local f="$1"
  case "$f" in *resource_bundle_accessor.swift) ;; *) return 0 ;; esac
  [ -f "$f" ] || return 0
  python3 - "$f" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
original = p.read_text()
if "Bundle.main.resourceURL" in original and "let buildPath" not in original:
    sys.exit(0)
declaration = re.search(r"static (?:nonisolated )?let module: Bundle", original)
resource = re.search(r'appendingPathComponent\("([\w.-]+\.bundle)"\)', original)
if not declaration or not resource:
    sys.exit(f"Unrecognized SwiftPM resource accessor: {p}")
name = resource[1]
p.write_text(f'''import Foundation

extension Foundation.Bundle {{
    {declaration[0]} = {{
        guard let resourceURL = Bundle.main.resourceURL,
              let bundle = Bundle(url: resourceURL.appendingPathComponent("{name}")) else {{
            Swift.fatalError("could not load resource bundle: {name}")
        }}
        return bundle
    }}()
}}
''')
PY
}
for a in "$@"; do
  if [[ "$a" == @* && -f "${a#@}" ]]; then
    while IFS= read -r line || [ -n "$line" ]; do
      line="${line%\"}"; line="${line#\"}"
      patch_file "$line" || exit 1
    done < "${a#@}"
  else
    patch_file "$a" || exit 1
  fi
done
exec "$real" "$@"
