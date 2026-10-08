#!/usr/bin/env bash
# Fails if the library source names an API that Apple lists as a "required reason" API
# (https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api).
# The SDK's PrivacyInfo.xcprivacy declares none, so adding one needs a compliance review and a
# truthful manifest entry first.
#
# This is a regression guard over known spellings (Swift names, Objective-C names and the raw string
# keys), not proof that a binary uses none of these APIs: indirect use through other APIs, or a
# spelling missing here, would pass. Before every release also inspect the archived app's privacy
# report in Xcode, and update this list when Apple updates theirs. Comments are scanned too, so do
# not name these APIs in the library's comments. Exits 2 if the scan itself fails.
# Usage (from the repository root, any OS): Tools/check-required-reason-apis.sh
set -euo pipefail
cd "$(dirname "$0")/.."

# Every name on Apple's list, in its Swift, Objective-C and raw-key spellings. Exact words only (no
# open-ended suffixes): "stat" must not match "state" or "status".
patterns=(
    # File timestamps
    'creationDate' 'creationDateKey' 'modificationDate' 'fileModificationDate'
    'contentModificationDate' 'contentModificationDateKey' 'contentAccessDate' 'contentAccessDateKey'
    'attributeModificationDate' 'attributeModificationDateKey'
    'NSFileCreationDate' 'NSFileModificationDate'
    'NSURLCreationDateKey' 'NSURLContentModificationDateKey' 'NSURLContentAccessDateKey'
    'NSURLAttributeModificationDateKey'
    'getattrlist' 'getattrlistbulk' 'fgetattrlist' 'getattrlistat' 'stat' 'fstat' 'fstatat' 'lstat'
    # System boot time
    'systemUptime' 'mach_absolute_time' 'kern\.boottime'
    # Disk space
    'volumeAvailableCapacity' 'volumeAvailableCapacityKey'
    'volumeAvailableCapacityForImportantUsage' 'volumeAvailableCapacityForImportantUsageKey'
    'volumeAvailableCapacityForOpportunisticUsage' 'volumeAvailableCapacityForOpportunisticUsageKey'
    'volumeTotalCapacity' 'volumeTotalCapacityKey'
    'NSURLVolumeAvailableCapacityKey' 'NSURLVolumeAvailableCapacityForImportantUsageKey'
    'NSURLVolumeAvailableCapacityForOpportunisticUsageKey' 'NSURLVolumeTotalCapacityKey'
    'systemFreeSize' 'systemSize' 'NSFileSystemFreeSize' 'NSFileSystemSize'
    'statfs' 'statvfs' 'fstatfs' 'fstatvfs'
    # Active keyboards
    'activeInputModes'
    # User defaults
    'UserDefaults' 'NSUserDefaults' 'CFPreferencesCopyValue' 'CFPreferencesCopyAppValue'
    'CFPreferencesGetAppBooleanValue' 'CFPreferencesGetAppIntegerValue' 'AppleLanguages'
)
regex="\\b($(IFS='|'; echo "${patterns[*]}"))\\b"

# Self-test: ordinary uses of listed APIs must be caught, and common words that merely contain a
# listed name must not, so that a wrong edit of the list fails here instead of passing silently.
must_match=(
    'try? url.resourceValues(forKeys: [.creationDateKey])'
    'try? url.resourceValues(forKeys: [.contentModificationDateKey])'
    'values.contentModificationDate'
    'let attributes = try fm.attributesOfItem(atPath: path); attributes[.modificationDate]'
    'URLResourceKey(rawValue: "NSURLContentModificationDateKey")'
    'fileModificationDate()'
    'stat(path, &info)'
    'ProcessInfo.processInfo.systemUptime'
    'mach_absolute_time()'
    'try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])'
    'attributes[.systemFreeSize]'
    'UITextInputMode.activeInputModes'
    'UserDefaults.standard.bool(forKey: "x")'
    'CFPreferencesCopyValue(key, app, user, host)'
)
must_not_match=('let state = status' 'static let x = 1' 'DispatchTime.now()' 'statistics64' 'startedAtMillis')
for line in "${must_match[@]}"; do
    if ! grep -qE "$regex" <<<"$line"; then
        echo "Self-test failed: the pattern list misses: $line" >&2
        exit 2
    fi
done
for line in "${must_not_match[@]}"; do
    if grep -qE "$regex" <<<"$line"; then
        echo "Self-test failed: the pattern list wrongly matches: $line" >&2
        exit 2
    fi
done

if [ -z "$(find Sources/DeviceInfoKit -type f -name '*.swift')" ]; then
    echo "No library sources found; refusing to report success." >&2
    exit 2
fi

set +e
matches=$(grep -rnE --include='*.swift' --include='*.h' --include='*.m' --include='*.c' "$regex" Sources/DeviceInfoKit)
status=$?
set -e
if [ "$status" -eq 0 ]; then
    echo "Possible required-reason API use found in the library:" >&2
    echo "$matches" >&2
    exit 1
elif [ "$status" -ne 1 ]; then
    echo "The scan failed (grep exit status $status)." >&2
    exit 2
fi
echo "No known required-reason API spellings found in Sources/DeviceInfoKit (also check the archive's privacy report)."
