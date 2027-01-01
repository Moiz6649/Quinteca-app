// One-time project setup. Run from the project folder:
//
//   flutter pub get
//   dart run tool/setup.dart
//
// It creates the android/ and ios/ folders, adds the permissions the app
// needs (local network, http, camera, microphone), sets the app name,
// and generates the Quinteca icon and launch screen.
import 'dart:io';

const appName = 'Quinteca';
const org = 'pt.quinteca';
const projectName = 'quinteca_home';
const marker = 'quinteca-setup';

Future<void> main() async {
  if (!File('pubspec.yaml').existsSync()) {
    stderr.writeln('Run this from the project folder (where pubspec.yaml is).');
    exit(1);
  }

  await _run('flutter', [
    'create',
    '--org',
    org,
    '--project-name',
    projectName,
    '--platforms',
    'android,ios',
    '.',
  ]);
  _patchAndroidManifest();
  _patchInfoPlist();
  await _run('flutter', ['pub', 'get']);
  await _run('dart', ['run', 'flutter_launcher_icons']);
  await _run('dart', ['run', 'flutter_native_splash:create']);

  stdout.writeln('\nAll set. Connect a phone and run:  flutter run');
}

Future<void> _run(String command, List<String> args) async {
  stdout.writeln('\n> $command ${args.join(' ')}');
  final process = await Process.start(
    command,
    args,
    runInShell: true,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await process.exitCode;
  if (code != 0) {
    stderr.writeln('Failed ($code): $command ${args.join(' ')}');
    exit(code);
  }
}

void _patchAndroidManifest() {
  final file = File('android/app/src/main/AndroidManifest.xml');
  if (!file.existsSync()) {
    stderr.writeln('AndroidManifest.xml not found - skipped.');
    return;
  }
  var xml = file.readAsStringSync();
  if (xml.contains(marker)) {
    stdout.writeln('AndroidManifest.xml already set up.');
    return;
  }

  const permissions = '''
    <!-- $marker -->
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-permission android:name="android.permission.RECORD_AUDIO"/>
    <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS"/>
    <uses-feature android:name="android.hardware.camera" android:required="false"/>
    <uses-feature android:name="android.hardware.microphone" android:required="false"/>
''';
  xml = xml.replaceFirst('<application', '$permissions    <application');

  // App name under the icon.
  xml = xml.replaceFirst(RegExp(r'android:label="[^"]*"'), 'android:label="$appName"');

  // Allow http:// (most controllers on the local network use plain http).
  if (!xml.contains('usesCleartextTraffic')) {
    xml = xml.replaceFirst(
      '<application',
      '<application\n        android:usesCleartextTraffic="true"',
    );
  }

  // Let url_launcher open links, phone numbers and e-mails in other apps.
  const queries = '''
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="http" />
        </intent>
        <intent>
            <action android:name="android.intent.action.DIAL" />
            <data android:scheme="tel" />
        </intent>
        <intent>
            <action android:name="android.intent.action.SENDTO" />
            <data android:scheme="mailto" />
        </intent>
''';
  if (xml.contains('<queries>')) {
    xml = xml.replaceFirst('<queries>', '<queries>\n$queries');
  } else {
    xml = xml.replaceFirst('</manifest>', '    <queries>\n$queries    </queries>\n</manifest>');
  }

  file.writeAsStringSync(xml);
  stdout.writeln('AndroidManifest.xml updated.');
}

void _patchInfoPlist() {
  final file = File('ios/Runner/Info.plist');
  if (!file.existsSync()) {
    stderr.writeln('Info.plist not found - skipped.');
    return;
  }
  var plist = file.readAsStringSync();
  if (plist.contains('NSLocalNetworkUsageDescription')) {
    stdout.writeln('Info.plist already set up.');
    return;
  }

  plist = plist.replaceFirst(
    RegExp(r'<key>CFBundleDisplayName</key>\s*<string>[^<]*</string>'),
    '<key>CFBundleDisplayName</key>\n\t<string>$appName</string>',
  );

  const extra = '''
	<key>NSAppTransportSecurity</key>
	<dict>
		<key>NSAllowsArbitraryLoadsInWebContent</key>
		<true/>
		<key>NSAllowsLocalNetworking</key>
		<true/>
	</dict>
	<key>NSLocalNetworkUsageDescription</key>
	<string>$appName connects to your home controller on your local network.</string>
	<key>NSCameraUsageDescription</key>
	<string>Used when you take a photo or use the camera inside your home dashboard.</string>
	<key>NSMicrophoneUsageDescription</key>
	<string>Used for voice control and intercom features in your home dashboard.</string>
	<key>NSPhotoLibraryUsageDescription</key>
	<string>Used when you upload a picture to your home dashboard.</string>
	<key>LSApplicationQueriesSchemes</key>
	<array>
		<string>https</string>
		<string>http</string>
		<string>tel</string>
		<string>mailto</string>
	</array>
''';
  final end = plist.lastIndexOf('</dict>');
  if (end < 0) {
    stderr.writeln('Info.plist has an unexpected format - skipped.');
    return;
  }
  plist = plist.substring(0, end) + extra + plist.substring(end);
  file.writeAsStringSync(plist);
  stdout.writeln('Info.plist updated.');
}
