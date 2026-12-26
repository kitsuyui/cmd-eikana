#!/usr/bin/env python3
"""Fail closed when a merge restores upstream identity or an executable update dependency."""
import plistlib
import re
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
errors = []
def require(condition, message):
    if not condition:
        errors.append(message)

info = plistlib.loads((root / 'cmd-eikana/Info.plist').read_bytes())
require(not any(key.startswith('SU') for key in info), 'Updater configuration was restored')
project = (root / '⌘英かな.xcodeproj/project.pbxproj').read_text()
require('XCRemoteSwiftPackageReference' not in project, 'Review new package dependencies before building')
require('PBXShellScriptBuildPhase' not in project, 'Review new build scripts before building')
require('Sparkle' not in project, 'Sparkle must not be linked')
require('io.github.dominion525.cmd-eikana' not in project, 'Upstream bundle ID was restored')
require(project.count('io.github.kitsuyui.cmd-eikana"') == 2, 'Main app bundle ID changed')
for source in (root / 'cmd-eikana').glob('*.swift'):
    require('import Sparkle' not in source.read_text(), f'Sparkle import in {source.name}')
for name in ('release.yml', 'release-notes.yml', 'homebrew-cask.yml'):
    workflow = (root / '.github/workflows' / name).read_text()
    # Deliberately accept only the current simple YAML layout. Unknown layouts
    # require review rather than silently skipping jobs (this is not a YAML parser).
    require(workflow.count("\njobs:\n") == 1, f'Unexpected jobs layout: {name}')
    jobs = workflow.split("\njobs:\n", 1)[-1].splitlines()
    headers = [i for i, line in enumerate(jobs)
               if line.startswith('  ') and len(line) > 2 and not line[2].isspace()
               and not line.lstrip().startswith('#')]
    require(bool(headers), f'No publishing jobs found: {name}')
    for index in headers:
        require(re.fullmatch(r'  [A-Za-z_][A-Za-z0-9_-]*:', jobs[index]) is not None,
                f'Unrecognized job header: {name}: {jobs[index]}')
        require(index + 1 < len(jobs) and jobs[index + 1] ==
                "    if: github.repository == 'dominion525/cmd-eikana'",
                f'Inherited publishing job is enabled: {name}: {jobs[index]}')

if len(sys.argv) > 1:
    app = Path(sys.argv[1])
    built = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    require(built.get('CFBundleIdentifier') == 'io.github.kitsuyui.cmd-eikana', 'Incorrect built bundle ID')
    require(not any(key.startswith('SU') for key in built), 'Built app contains updater configuration')
    require(not list(app.rglob('Sparkle.framework')), 'Built app contains Sparkle')
    binary = app / 'Contents/MacOS' / built['CFBundleExecutable']
    architectures = subprocess.check_output(['lipo', '-archs', str(binary)], text=True).strip()
    require(architectures == 'arm64', f'Unexpected architecture: {architectures}')
    linked = subprocess.check_output(['otool', '-L', str(binary)], text=True)
    require('Sparkle' not in linked, 'Binary links Sparkle')
    require(built.get('LSMinimumSystemVersion') == '26.0', 'Expected macOS 26 or later')
    require('CFBundleURLTypes' not in built, 'Unexpected URL handler')
    require(not (app / 'Contents/Library/LoginItems').exists(), 'Unexpected login helper')
    require(not any(path.is_symlink() for path in app.rglob('*')), 'Unexpected symlink in app')
    executables = [p for p in app.rglob('*') if p.is_file() and p.stat().st_mode & 0o111]
    require(executables == [binary], 'Unexpected executable in app')

    signed = subprocess.check_output(['codesign', '-d', '--entitlements', '-', '--xml', str(app)])
    require(plistlib.loads(signed) == {'com.apple.security.app-sandbox': True},
            'Only the App Sandbox entitlement is allowed')
    signature = subprocess.check_output(['codesign', '-dvv', str(app)], stderr=subprocess.STDOUT,
                                        text=True)
    require(re.search(r'flags=.*\bruntime\b', signature), 'Hardened Runtime is required')
    load_commands = subprocess.check_output(['xcrun', 'vtool', '-show-build', str(binary)], text=True)
    require(re.search(r'minos\s+26\.0\b', load_commands), 'Unexpected minimum OS in executable')
    imports = subprocess.check_output(['xcrun', 'nm', '-u', str(binary)], text=True)
    for api in ('CGEventTapCreate', 'CGPreflightListenEventAccess', 'CGRequestListenEventAccess',
                'TISSelectInputSource',
                'CGPreflightPostEventAccess', 'CGRequestPostEventAccess',
                'CGEventCreateKeyboardEvent', 'CGEventPost'):
        require(f'_{api}' in imports.split(), f'Missing {api}')
    for api in ('AXIsProcessTrusted', 'AXUIElement', 'CGEventTapPost', 'CGEventPostTo',
                'CGEventKeyboardGetUnicodeString', 'CGEventKeyboardSetUnicodeString',
                'CGEventSetIntegerValueField', 'CGEventSourceKeyState', 'CGEventCreateMouseEvent', 'TISEnableInputSource',
                'AESend', 'SMLoginItemSetEnabled', 'SMAppService', 'NSURLSession', 'NSAppleScript'):
        require(api not in imports, f'Unexpected API in Command-only build: {api}')
if errors:
    raise SystemExit('\n'.join(errors))
print('Fork identity, dependency and publishing checks passed.')
