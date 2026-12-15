/// The privacy policy, shown in Settings → Privacy policy. PRIVACY.md in the
/// repository holds the same text (a test keeps them in step); host that file
/// at a public link for the Play Store and App Store listings.
library;

const String privacyPolicyUpdated = '16 December 2026';

const List<(String, String)> privacyPolicy = [
  (
    'In short',
    'Money Tracker keeps your money records on your phone. There is no '
        'account, no server of ours, no ads, no analytics and no tracking. '
        'We (the developer) never receive your data.',
  ),
  (
    'What the app stores',
    'Entries, bills, loans, investments, money owed, shortcuts and settings '
        'you type in or import. They stay in the app’s private storage on '
        'your phone and are deleted when you uninstall the app or clear its '
        'data.',
  ),
  (
    'When data leaves your phone',
    'Only when you choose to:\n'
        '• Export, PDF report or backup file: saved or shared where you pick.\n'
        '• Google Drive backup (optional): an encrypted backup file goes to a '
        'hidden app folder in your own Google Drive, after you sign in with '
        'Google. Only this app can read that folder; the password-protected '
        'file can’t be opened without your password.\n'
        '• Read with AI (optional, Pro): the screenshot you choose is sent to '
        'the AI provider you picked (Anthropic or OpenAI) using your own API '
        'key. Their privacy policy applies to that request. Nothing is sent '
        'unless you add a key, turn AI reading on and tap the button.',
  ),
  (
    'Reading on the phone',
    'Screenshots and EPF passbooks are read on the phone with Google ML Kit '
        'text recognition. The images are not uploaded. ML Kit may send '
        'Google anonymous diagnostic and usage information about the '
        'recognition feature itself (not your images or text).',
  ),
  (
    'Purchases',
    'Pro is bought through Google Play (or the App Store). The store handles '
        'payment; the app only learns whether Pro is unlocked.',
  ),
  (
    'Your keys and PIN',
    'Your AI key is kept in the phone’s secure storage (Android Keystore / '
        'iOS Keychain). It is never put in backups, exports or logs. Backups '
        'never contain the AI key or the app lock PIN.',
  ),
  (
    'Permissions',
    'Notifications: bill and income reminders. Biometrics: optional app '
        'lock. Internet: only for the optional Drive backup, AI reading and '
        'purchases. Photos and files are opened only through the system '
        'picker, one file you choose at a time.',
  ),
  (
    'Children',
    'The app is not directed at children under 13 and does not knowingly '
        'collect anything from them.',
  ),
  (
    'Changes and contact',
    'If this policy changes, the new version appears in the app and on the '
        'project page with a new date. Questions: open an issue at '
        'github.com/piyushjaiswal7668/money-tracker/issues.',
  ),
];

/// The policy as Markdown, the same text as PRIVACY.md.
String privacyPolicyMarkdown() => [
  '# Money Tracker privacy policy',
  '',
  'Last updated: $privacyPolicyUpdated',
  for (final (title, body) in privacyPolicy) ...['', '## $title', '', body],
  '',
].join('\n');
