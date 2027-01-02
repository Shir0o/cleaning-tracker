import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class PrivacyPolicyPage extends StatelessWidget {
  static bool testingMode = false;

  const PrivacyPolicyPage({super.key});

  TextStyle _safeGoogleFont(TextStyle Function() fontFn) {
    if (testingMode) return const TextStyle();
    return fontFn();
  }

  /// Accent green that clears WCAG AA (>= 4.5:1) on both the light and dark
  /// app surfaces.
  Color _sectionTitleColor(ColorScheme colorScheme) {
    return colorScheme.brightness == Brightness.dark
        ? const Color(0xFF7FD3A4)
        : const Color(0xFF2E6B4E);
  }

  /// Muted text that still clears WCAG AA (>= 4.5:1) on both the surface and
  /// card backgrounds used by the app.
  Color _mutedTextColor(ColorScheme colorScheme) {
    return colorScheme.brightness == Brightness.dark
        ? const Color(0xFF9AA48F)
        : const Color(0xFF5E6857);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        leadingWidth: 72,
        leading: _buildBackButton(context, colorScheme),
        shape: Border(
          bottom: BorderSide(color: colorScheme.onSurface, width: 2),
        ),
        title: Text(
          'PRIVACY POLICY',
          style: _safeGoogleFont(
            () => GoogleFonts.spaceGrotesk(
              fontWeight: FontWeight.bold,
              fontSize: 24,
              letterSpacing: -0.5,
              color: colorScheme.onSurface,
            ),
          ),
        ),
        centerTitle: false,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionTitle('01. DATA COLLECTION', colorScheme),
            _buildSectionText(
              'Cleaning Tracker is designed with a "Local First" philosophy. All your cleaning data, tasks, completion history, notes, and settings are stored locally on your device in the app\'s private SQLite database and local preferences. We do not maintain a central server or database of your personal activity, and the app contains no analytics, advertising, or tracking SDKs. If you enable Google Drive Sync, Google Sign-In provides your Google account email address and Google account identifier so the app can show which account is connected and authorize Drive access; the app displays that email address in Settings and does not send it to or store it on our servers.',
              colorScheme,
            ),
            const SizedBox(height: 32),
            _buildSectionTitle('02. LOCAL STORAGE & ENCRYPTION', colorScheme),
            _buildSectionText(
              'Your local database and local preferences are stored in the app\'s private sandbox and are not encrypted at rest by the app. They are protected by your device\'s operating system and lock-screen security. If you enable Google Drive Sync, the backup file is also uploaded as plaintext JSON and is protected by your Google Account security. We evaluated app-level database encryption (for example SQLCipher) and chose to disclose this plaintext storage scope instead; we will revisit encryption in a future release.',
              colorScheme,
            ),
            const SizedBox(height: 32),
            _buildSectionTitle('03. GOOGLE DRIVE SYNC', colorScheme),
            _buildSectionText(
              'Google Drive Sync is optional and opt-in: the app does not connect to Google or upload anything unless you enable sync in Settings. When enabled, Google Sign-In authorizes the app with the drive.file scope, which lets it access only files it creates. The app uploads cleaning_tracker_backup.json, containing your tasks, completion history, and app settings, to your personal Google Drive. We do not see or store your Google account credentials, email address, backup files, or other personal information on our own servers. The backup remains in your Drive until you delete it there; disabling sync stops future backups but does not delete existing backups.',
              colorScheme,
            ),
            const SizedBox(height: 32),
            _buildSectionTitle('04. THIRD-PARTY SERVICES', colorScheme),
            _buildSectionText(
              'The app uses Google Sign-In and the Google Drive API only when you enable Drive Sync; your use of those services is subject to Google\u2019s Privacy Policy. We do not share your data with any other third parties, except when you turn on the optional AI connector in Settings: the app then sends chore names, rooms, intervals, due dates and completion dates (never notes) to the connector server you deploy and run yourself, and AI apps you connect can read them there. We do not operate that server and receive none of that data; your use of the AI app is subject to that app\u2019s privacy policy. The app\'s typefaces are bundled locally with the app, so the app makes no runtime font requests to third-party servers. Reminders are scheduled locally on your device and are not sent through a push notification server.',
              colorScheme,
            ),
            const SizedBox(height: 32),
            _buildSectionTitle('05. DATA RETENTION & DELETION', colorScheme),
            _buildSectionText(
              'Local tasks, history, and settings are retained on your device until you delete them, clear the app\'s storage, or uninstall the app. On Android, system auto-backup is disabled, so Android does not copy app data to your Google account. On iOS, local app data is included in iCloud or device backups unless you disable iCloud backup or exclude the app in your device backup settings. Any Drive backup remains in your Google Drive until you delete the file there; disabling sync does not delete existing backups. If you turn on the AI connector, the published copy stays on the server you run until you tap Turn off and erase in Settings, which erases it and disconnects every AI app; turning the connector off on this device removes the saved address and sync token, and deleting the connector Worker in your own Cloudflare account also removes it. We hold no server-side copy of your data.',
              colorScheme,
            ),
            const SizedBox(height: 32),
            _buildSectionTitle('06. YOUR RIGHTS (CALIFORNIA)', colorScheme),
            _buildSectionText(
              'Under the California Online Privacy Protection Act (CalOPPA) and the California Consumer Privacy Act (CCPA), as amended by the CPRA, California residents have the right to Know, Delete, and Correct their personal information, and not to be discriminated against for exercising these rights. The categories of personal information the app handles are Google account identifiers (email address and account identifier) when you enable Drive sync and the app content you create (tasks, completion history, notes, and settings); we use them only for the purposes of providing local tracking, optional Drive backup, and account display. We do not sell personal information or share it for cross-context behavioral advertising, and we do not collect sensitive personal information. You can exercise the rights to know, delete, and correct directly on your device and in your Google Drive; because we do not store your data on our servers, we cannot access it for you. For policy changes, we will post the updated policy in the app, update the version and effective date shown below, and describe material changes in the app\'s release notes; continued use after the effective date constitutes acceptance.',
              colorScheme,
            ),
            const SizedBox(height: 32),
            _buildSectionTitle('07. CONTACT', colorScheme),
            _buildSectionText(
              'Questions or requests about this policy or your privacy rights can be sent to yilongwang05@gmail.com. We aim to respond within 45 days. For security vulnerabilities, please use GitHub\u2019s private vulnerability reporting as described in SECURITY.md.',
              colorScheme,
            ),
            const SizedBox(height: 48),
            Center(
              child: Text(
                'VERSION 2.2.0 - EFFECTIVE JANUARY 2, 2027',
                style: _safeGoogleFont(
                  () => GoogleFonts.chivoMono(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _mutedTextColor(colorScheme),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildBackButton(BuildContext context, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Center(
        child: SizedBox(
          width: 48,
          height: 48,
          child: Material(
            color: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: colorScheme.onSurface, width: 2),
            ),
            clipBehavior: Clip.antiAlias,
            child: Tooltip(
              message: 'Back',
              child: InkWell(
                onTap: () => Navigator.of(context).pop(),
                child: Center(
                  child: Icon(
                    Icons.arrow_back,
                    color: colorScheme.onSurface,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: _safeGoogleFont(
          () => GoogleFonts.spaceGrotesk(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            letterSpacing: 1.0,
            color: _sectionTitleColor(colorScheme),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionText(String text, ColorScheme colorScheme) {
    return Text(
      text,
      style: _safeGoogleFont(
        () => GoogleFonts.inter(
          fontSize: 14,
          height: 1.6,
          color: colorScheme.onSurface,
        ),
      ),
    );
  }
}
