"""Check the unsigned iOS bundle once per build, including build-only CI."""
import plistlib
import sys
from pathlib import Path

app = Path(sys.argv[1])


def require(ok, message):
    if not ok:
        raise SystemExit('iOS checks failed: ' + message)


info = plistlib.loads((app / 'Info.plist').read_bytes())
require(info['CFBundleIdentifier'] == 'solimanali.openlist.ios', 'app identifier')
require(info.get('CFBundleDisplayName') == 'Openlist', 'display name')
require(info.get('MinimumOSVersion') == '27.0', 'iOS 27 deployment target')
require(info.get('UIDeviceFamily') == [1, 2], 'iPhone and iPad device families')
orientations = info.get('UISupportedInterfaceOrientations~iphone', info.get('UISupportedInterfaceOrientations'))
require(orientations == ['UIInterfaceOrientationPortrait'], 'iPhone portrait orientation')
require(set(info.get('UISupportedInterfaceOrientations~ipad', [])) == {
    'UIInterfaceOrientationPortrait', 'UIInterfaceOrientationPortraitUpsideDown',
    'UIInterfaceOrientationLandscapeLeft', 'UIInterfaceOrientationLandscapeRight',
}, 'iPad supports all orientations')
require(not info.get('UIRequiresFullScreen', False), 'iPad supports window resizing')
require(info.get('UIApplicationSceneManifest', {}).get('UIApplicationSupportsMultipleScenes') is False,
        'the library navigator and undo manager belong to one window')
require('remote-notification' in info.get('UIBackgroundModes', []), 'CloudKit pushes need remote-notification')
require(info.get('NSSupportsLiveActivities') is True, 'Live Activities')
require(bool(info.get('NSCalendarsFullAccessUsageDescription')), 'calendar usage description')
require(info.get('ITSAppUsesNonExemptEncryption') is False, 'export compliance')
require(info.get('CFBundleURLTypes', [{}])[0].get('CFBundleURLSchemes') == ['openlist'], 'item-link scheme')
# An unsigned build has no CloudKit entitlement, so it must not ask for CloudKit.
require(info.get('OpenlistICloudEnvironment') == '', 'unsigned builds must run local-only')
require('OpenlistReviewSession' not in info and 'OpenlistDevelopment' not in info, 'no review or Dev markers')
require((app / 'PrivacyInfo.xcprivacy').is_file(), 'privacy manifest')
icon = info.get('CFBundleIcons', {}).get('CFBundlePrimaryIcon', {}).get('CFBundleIconName')
require((app / 'Assets.car').is_file() and icon == 'Openlist', 'app icon')
ipad_icon = info.get('CFBundleIcons~ipad', {}).get('CFBundlePrimaryIcon', {}).get('CFBundleIconName')
require(ipad_icon == 'Openlist', 'iPad app icon')

widget = app / 'PlugIns/OpenlistiOSWidget.appex'
winfo = plistlib.loads((widget / 'Info.plist').read_bytes())
require(winfo['CFBundleIdentifier'] == 'solimanali.openlist.ios.widget', 'widget identifier')
require(winfo.get('UIDeviceFamily') == [1, 2], 'widget iPhone and iPad device families')
require(winfo['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.widgetkit-extension', 'WidgetKit extension')
require((widget / 'PrivacyInfo.xcprivacy').is_file(), 'widget resources')
share = app / 'PlugIns/OpenlistiOSShare.appex'
sinfo = plistlib.loads((share / 'Info.plist').read_bytes())
require(sinfo['CFBundleIdentifier'] == 'solimanali.openlist.ios.share', 'share extension identifier')
require(sinfo.get('UIDeviceFamily') == [1, 2], 'share extension iPhone and iPad device families')
require(sinfo['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.share-services', 'Share sheet extension')
require(sinfo['NSExtension']['NSExtensionPrincipalClass'] == 'OpenlistiOSShare.ShareViewController', 'share extension entry point')
rule = sinfo['NSExtension']['NSExtensionAttributes']['NSExtensionActivationRule']
require(rule.get('NSExtensionActivationSupportsText') is True and rule.get('NSExtensionActivationSupportsWebURLWithMaxCount') == 1,
        'shares text and a web link')
require((share / 'PrivacyInfo.xcprivacy').is_file(), 'share extension privacy manifest')
# build-for-testing also copies the hosted unit tests into PlugIns.
require(sorted(p.name for p in (app / 'PlugIns').glob('*.appex')) == ['OpenlistiOSShare.appex', 'OpenlistiOSWidget.appex'],
        'only the widget and the share extension are embedded')
print('Verified the app, widget and share extension for iPhone and iPad.')
