import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_connector.dart';
import 'drive_service.dart';
import 'log_history_page.dart';
import 'main.dart' show themeNotifier, roomThemes, DashboardScreen;
import 'notification_service.dart';
import 'privacy_policy_page.dart';

const _primary = Color(0xFF3A7D5C);

const List<String> reminderTimeOptions = [
  '08:00 AM',
  '09:00 AM',
  '10:00 AM',
  '07:00 PM',
];

const List<String> notifyBeforeOptions = [
  'SAME DAY',
  '1 DAY',
  '2 DAYS',
  '3 DAYS',
  '4 DAYS',
  '5 DAYS',
  '1 WEEK',
  '2 WEEKS',
];

/// Settings shown as the fourth dashboard tab. Every control here is saved
/// to SharedPreferences and, for reminders, reschedules notifications.
class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key, this.connector});

  /// Overridable for tests.
  final AiConnector? connector;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> with WidgetsBindingObserver {
  bool _notificationsEnabled = true;
  String _notifyBefore = '2 DAYS';
  String _reminderTime = '09:00 AM';
  String _interfaceTheme = 'LIGHT';
  Set<String> _mutedRooms = {};
  String _lastBackupTime = 'Never';
  GoogleSignInAccount? _currentUser;
  late final AiConnector _connector = widget.connector ?? AiConnector.instance;
  final TextEditingController _aiUrl = TextEditingController();
  final TextEditingController _aiToken = TextEditingController();
  bool _aiConnectorOn = false;
  bool _aiBusy = false;
  String _aiAddress = '';
  AiConnectorPublication? _aiPublication;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadSettings();
    _loadConnector();
    _checkNotificationPermission();
    DriveService().addListener(_onDriveServiceChange);
    _connector.error.addListener(_onConnectorError);
    _currentUser = DriveService().currentUser;
  }

  @override
  void dispose() {
    DriveService().removeListener(_onDriveServiceChange);
    _connector.error.removeListener(_onConnectorError);
    _aiUrl.dispose();
    _aiToken.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onConnectorError() {
    if (mounted) setState(() {});
  }

  Future<void> _loadConnector() async {
    try {
      final saved = await _connector.settings();
      final publication = await _connector.lastPublication();
      if (!mounted) return;
      setState(() {
        _aiConnectorOn = saved != null;
        _aiAddress = saved?.baseUrl.toString() ?? '';
        _aiPublication = publication;
      });
    } on AiConnectorException catch (failure) {
      _connector.error.value = failure.message;
    } catch (_) {
      // The card stays off when secure storage is unavailable.
    }
  }

  Future<void> _turnOnAiConnector() async {
    final AiConnectorSettings settings;
    try {
      settings = AiConnectorSettings.parse(_aiUrl.text, _aiToken.text);
    } on AiConnectorException catch (failure) {
      _connector.error.value = failure.message;
      if (mounted) setState(() {});
      return;
    }
    setState(() => _aiBusy = true);
    try {
      final publication = await _connector.turnOn(settings);
      if (!mounted) return;
      _aiUrl.clear();
      _aiToken.clear();
      setState(() {
        _aiBusy = false;
        _aiConnectorOn = true;
        _aiAddress = settings.baseUrl.toString();
        _aiPublication = publication;
      });
      _showSnack('AI connector is on.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _aiBusy = false);
    }
  }

  Future<void> _publishAiConnectorNow() async {
    setState(() => _aiBusy = true);
    try {
      final publication = await _connector.publish();
      if (!mounted) return;
      setState(() {
        _aiBusy = false;
        _aiPublication = publication;
      });
      _showSnack('Chores published.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _aiBusy = false);
    }
  }

  Future<void> _turnOffAiConnector() async {
    setState(() => _aiBusy = true);
    try {
      await _connector.turnOff();
      if (!mounted) return;
      setState(() {
        _aiBusy = false;
        _aiConnectorOn = false;
        _aiAddress = '';
        _aiPublication = null;
      });
      _showSnack('AI connector erased and turned off.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _aiBusy = false);
    }
  }

  String _publishedAgo(DateTime at) {
    final diff = DateTime.now().difference(at.toLocal());
    if (diff.isNegative || diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkNotificationPermission();
    }
  }

  void _onDriveServiceChange() {
    if (mounted) {
      _loadSettings();
      setState(() => _currentUser = DriveService().currentUser);
    }
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _notificationsEnabled = prefs.getBool('notifications_enabled') ?? true;
      _notifyBefore = prefs.getString('notifyBeforeExpiry') ?? '2 DAYS';
      _reminderTime = prefs.getString('dailyReminderTime') ?? '09:00 AM';
      _interfaceTheme = prefs.getString('interfaceTheme') ?? 'LIGHT';
      _mutedRooms = (prefs.getStringList(mutedRoomsPrefKey) ?? []).toSet();

      final lastBackup = prefs.getString('last_backup_time');
      if (lastBackup != null) {
        final diff = DateTime.now().difference(DateTime.parse(lastBackup));
        if (diff.inMinutes < 1) {
          _lastBackupTime = 'Just now';
        } else if (diff.inHours < 1) {
          _lastBackupTime = '${diff.inMinutes}m ago';
        } else if (diff.inDays < 1) {
          _lastBackupTime = '${diff.inHours}h ago';
        } else {
          _lastBackupTime = '${diff.inDays}d ago';
        }
      }
    });
  }

  Future<void> _checkNotificationPermission() async {
    if (DashboardScreen.testingMode) return;
    try {
      final status = await Permission.notification.status;
      if (mounted && !status.isGranted && _notificationsEnabled) {
        setState(() => _notificationsEnabled = false);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('notifications_enabled', false);
      }
    } catch (_) {}
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _setNotificationsEnabled(bool value) async {
    if (value) {
      final status = await Permission.notification.status;
      if (!status.isGranted) {
        final result = await Permission.notification.request();
        if (!result.isGranted) {
          if (mounted) {
            _showSnack('Please enable notifications in system settings.');
          }
          return;
        }
      }
    }
    setState(() => _notificationsEnabled = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notifications_enabled', value);
    // An empty list cancels everything when reminders are off.
    await NotificationService().rescheduleAll(value ? null : []);
  }

  Future<void> _setRoomEnabled(String categoryKey, bool enabled) async {
    setState(() {
      enabled ? _mutedRooms.remove(categoryKey) : _mutedRooms.add(categoryKey);
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(mutedRoomsPrefKey, _mutedRooms.toList());
    await NotificationService().rescheduleAll();
  }

  Future<void> _setTheme(String value) async {
    setState(() => _interfaceTheme = value);
    themeNotifier.value = switch (value) {
      'DARK' => ThemeMode.dark,
      'SYSTEM' => ThemeMode.system,
      _ => ThemeMode.light,
    };
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('interfaceTheme', value);
  }

  Future<void> _pickOption({
    required String title,
    required List<String> options,
    required String current,
    required String prefKey,
    required ValueChanged<String> apply,
  }) async {
    final palette = _Palette(Theme.of(context).brightness == Brightness.dark);
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.75,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: palette.text,
                  ),
                ),
              ),
              for (final option in options)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: option == current
                        ? palette.tint
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.pop(context, option),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _formatOption(option),
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: option == current
                                        ? FontWeight.w900
                                        : FontWeight.w700,
                                    color: option == current
                                        ? palette.accentText
                                        : palette.text,
                                  ),
                                ),
                              ),
                              if (option == current)
                                Icon(Icons.check, color: palette.accentText),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || picked == current) return;
    setState(() => apply(picked));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefKey, picked);
    await NotificationService().rescheduleAll();
  }

  /// '2 DAYS' -> '2 days', 'SAME DAY' -> 'Same day', '09:00 AM' -> '9:00 AM'.
  String _formatOption(String value) {
    if (value.contains(':')) {
      return value.startsWith('0') ? value.substring(1) : value;
    }
    final lower = value.toLowerCase();
    return lower[0].toUpperCase() + lower.substring(1);
  }

  Future<void> _handleSignIn() async {
    try {
      await DriveService().setSyncEnabled(true);
    } catch (_) {
      if (kDebugMode) debugPrint('Sign in error');
      if (mounted) {
        _showSnack('Sign in failed. Please check your configuration.');
      }
    }
  }

  Future<void> _handleBackup() async {
    try {
      await DriveService().syncFiles();
      if (mounted) _showSnack('Backup successful!');
    } catch (_) {
      if (mounted) _showSnack('Backup failed. Please try again.');
    }
  }

  Future<void> _handleDisconnect() async {
    try {
      await DriveService().setSyncEnabled(false);
      await DriveService().signOut();
      if (mounted) {
        setState(() => _currentUser = null);
        _showSnack(
          'Drive sync disabled. Existing backups remain in Google Drive.',
        );
      }
    } catch (_) {
      if (mounted) _showSnack('Could not disconnect. Please try again.');
    }
  }

  Future<void> _handleRestore() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          'Restore from backup?',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        content: const Text(
          'This replaces all tasks and settings on this device with your '
          'Google Drive backup. It can\'t be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );
    try {
      await DriveService().restoreFromBackup();
      if (!mounted) return;
      Navigator.pop(context); // Pop loading
      _showSnack('Restore successful!');
      _loadSettings();
      await NotificationService().rescheduleAll();
    } catch (_) {
      if (!mounted) return;
      Navigator.pop(context); // Pop loading
      _showSnack('Restore failed. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = _Palette(isDark);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
      children: [
        _section(palette, 'Reminders', [
          _row(
            palette,
            icon: Icons.notifications_none,
            title: 'Reminders',
            subtitle: 'Get notified when tasks are due',
            trailing: Switch(
              value: _notificationsEnabled,
              activeTrackColor: _primary,
              onChanged: _setNotificationsEnabled,
            ),
          ),
          _row(
            palette,
            icon: Icons.schedule,
            title: 'Time',
            value: _formatOption(_reminderTime),
            enabled: _notificationsEnabled,
            onTap: () => _pickOption(
              title: 'Reminder time',
              options: reminderTimeOptions,
              current: _reminderTime,
              prefKey: 'dailyReminderTime',
              apply: (v) => _reminderTime = v,
            ),
          ),
          _row(
            palette,
            icon: Icons.event_outlined,
            title: 'Heads-up',
            subtitle: 'How early to warn before a task is due',
            value: _notifyBefore == 'SAME DAY'
                ? 'Same day'
                : '${_formatOption(_notifyBefore)} early',
            enabled: _notificationsEnabled,
            onTap: () => _pickOption(
              title: 'Heads-up',
              options: notifyBeforeOptions,
              current: _notifyBefore,
              prefKey: 'notifyBeforeExpiry',
              apply: (v) => _notifyBefore = v,
            ),
          ),
          _row(
            palette,
            icon: Icons.send_outlined,
            title: 'Send a test notification',
            onTap: () async {
              await NotificationService().showTestNotification();
              if (mounted) {
                _showSnack(
                  'Test notification sent. Check the notification shade.',
                );
              }
            },
          ),
        ]),
        _section(palette, 'Remind me about', [
          for (final room in roomThemes)
            _row(
              palette,
              icon: room.icon,
              iconColor: room.accent(isDark),
              iconTint: room.tint(isDark),
              title: room.name,
              enabled: _notificationsEnabled,
              trailing: Switch(
                value: !_mutedRooms.contains(room.categoryKey),
                activeTrackColor: _primary,
                onChanged: _notificationsEnabled
                    ? (v) => _setRoomEnabled(room.categoryKey, v)
                    : null,
              ),
            ),
        ]),
        _sectionHeader(palette, 'Appearance'),
        _card(
          palette,
          padding: const EdgeInsets.all(6),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final textScaler = MediaQuery.textScalerOf(context);
              // "System" is the longest label (6 chars); reserve 1em per glyph
              // so labels never need per-button scaling.
              final inlineNeeds = 22 + textScaler.scale(13) * 6;
              final perButton = constraints.maxWidth / 3 - 8;
              final stacked =
                  constraints.maxWidth < 330 || perButton < inlineNeeds;
              return Row(
                children: [
                  for (final (value, label, icon) in const [
                    ('LIGHT', 'Light', Icons.light_mode_outlined),
                    ('DARK', 'Dark', Icons.dark_mode_outlined),
                    ('SYSTEM', 'System', Icons.phone_iphone),
                  ])
                    Expanded(
                      child: _themeButton(
                        palette,
                        label: label,
                        icon: icon,
                        selected: _interfaceTheme == value,
                        stacked: stacked,
                        onTap: () => _setTheme(value),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 20),
        _sectionHeader(palette, 'Backup'),
        _card(
          palette,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: _iconBadge(
                      Icons.cloud_outlined,
                      _primary,
                      palette.tint,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Google Drive', style: palette.title),
                        Text(
                          _currentUser != null
                              ? '${_currentUser!.email} · Last backup: $_lastBackupTime'
                              : 'Back up your tasks to your own Drive',
                          style: palette.subtitle,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_currentUser == null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.tint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Notice at Collection',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: palette.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Signing in with Google provides this app with your '
                        'Google account email address and Google account '
                        'identifier to display the connected account and '
                        'authorize Google Drive backup. Your data stays on '
                        'your device and in your own Google Drive.',
                        style: palette.subtitle,
                      ),
                      const SizedBox(height: 4),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: palette.accentText,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(48, 48),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const PrivacyPolicyPage(),
                          ),
                        ),
                        child: const Text(
                          'Privacy Policy',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (_currentUser == null)
                _primaryButton('Sign in to back up', _handleSignIn)
              else
                Row(
                  children: [
                    Expanded(
                      child: _primaryButton('Back up now', _handleBackup),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          foregroundColor: palette.text,
                          side: BorderSide(color: palette.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _handleRestore,
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Restore…',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              if (_currentUser != null) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    foregroundColor: palette.text,
                    side: BorderSide(color: palette.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _handleDisconnect,
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Disconnect',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        _sectionHeader(palette, 'AI connector'),
        _aiConnectorCard(palette),
        const SizedBox(height: 20),
        _section(palette, 'About', [
          _row(
            palette,
            icon: Icons.history,
            title: 'Cleaning history',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (context) => const LogHistoryPage()),
            ),
          ),
          _row(
            palette,
            icon: Icons.privacy_tip_outlined,
            title: 'Privacy policy',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => const PrivacyPolicyPage(),
              ),
            ),
          ),
        ]),
      ],
    );
  }

  Widget _sectionHeader(_Palette palette, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: palette.muted,
        ),
      ),
    );
  }

  Widget _card(_Palette palette, {required Widget child, EdgeInsets? padding}) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _section(_Palette palette, String title, List<Widget> rows) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader(palette, title),
          _card(
            palette,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, indent: 66, color: palette.divider),
                  rows[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _iconBadge(IconData icon, Color color, Color tint) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: color, size: 20),
    );
  }

  Widget _row(
    _Palette palette, {
    required IconData icon,
    required String title,
    Color iconColor = _primary,
    Color? iconTint,
    String? subtitle,
    String? value,
    Widget? trailing,
    VoidCallback? onTap,
    bool enabled = true,
  }) {
    final alignTop = subtitle != null;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              crossAxisAlignment: alignTop
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: alignTop ? 2 : 0),
                  child: _iconBadge(icon, iconColor, iconTint ?? palette.tint),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (value == null)
                        Text(title, style: palette.title)
                      else
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 2,
                            children: [
                              Text(title, style: palette.title),
                              Text(
                                value,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: palette.accentText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (subtitle != null)
                        Text(subtitle, style: palette.subtitle),
                    ],
                  ),
                ),
                ?trailing,
                if (onTap != null && enabled) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right, color: palette.muted, size: 20),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _themeButton(
    _Palette palette, {
    required String label,
    required IconData icon,
    required bool selected,
    required bool stacked,
    required VoidCallback onTap,
  }) {
    final color = selected ? palette.accentText : palette.text;
    final iconWidget = Icon(icon, size: 16, color: color);
    final labelWidget = Text(
      label,
      maxLines: 1,
      softWrap: false,
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color),
    );
    return Material(
      color: selected ? palette.tint : Colors.transparent,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 4,
              vertical: stacked ? 6 : 8,
            ),
            child: Center(
              child: stacked
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        iconWidget,
                        const SizedBox(height: 4),
                        labelWidget,
                      ],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        iconWidget,
                        const SizedBox(width: 6),
                        labelWidget,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _aiConnectorCard(_Palette palette) {
    final error = _connector.error.value;
    final publication = _aiPublication;
    return _card(
      palette,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: _iconBadge(Icons.hub_outlined, _primary, palette.tint),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('AI connector', style: palette.title),
                    Text(
                      _aiConnectorOn
                          ? 'On · let an AI app read your chores'
                          : 'Off · let an AI app read your chores and due days',
                      style: palette.subtitle,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Only chore names, rooms, intervals, due dates and completion '
            'dates leave this phone. Notes are never sent.',
            style: palette.subtitle,
          ),
          if (!_aiConnectorOn) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _aiUrl,
              enabled: !_aiBusy,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Connector address',
                hintText: 'https://example.com',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _aiToken,
              enabled: !_aiBusy,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Sync token',
                helperText:
                    'The CLEANING_SYNC_TOKEN you set in Cloudflare, not the '
                    'access password.',
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: 14),
            _primaryButton(
              'Turn on and publish',
              _aiBusy ? null : _turnOnAiConnector,
            ),
          ] else ...[
            const SizedBox(height: 10),
            Text('Address: $_aiAddress', style: palette.subtitle),
            Text(
              publication == null
                  ? 'Last published: never'
                  : 'Last published: ${_publishedAgo(publication.at)}',
              style: palette.subtitle,
            ),
            const SizedBox(height: 12),
            _primaryButton(
              'Publish now',
              _aiBusy ? null : _publishAiConnectorNow,
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: palette.text,
                side: BorderSide(color: palette.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _aiBusy ? null : _turnOffAiConnector,
              child: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Turn off and erase',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: 10),
            Text(
              error,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _primaryButton(String label, VoidCallback? onPressed) {
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        backgroundColor: _primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: onPressed,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
    );
  }
}

/// Colors matching the dashboard's sage palette in main.dart.
class _Palette {
  _Palette(bool isDark)
    : card = isDark ? const Color(0xFF1E211A) : Colors.white,
      border = isDark ? const Color(0x14FFFFFF) : const Color(0xFFDDE3D8),
      divider = isDark ? const Color(0x14FFFFFF) : const Color(0xFFEEF1EA),
      text = isDark ? const Color(0xFFEEF2E9) : const Color(0xFF26301F),
      muted = isDark ? const Color(0xFF9AA48F) : const Color(0xFF5E6857),
      tint = isDark ? const Color(0x2E4A9B73) : const Color(0xFFEAF3EC),
      accentText = isDark ? const Color(0xFF7FD3A4) : const Color(0xFF2E6B4E);

  final Color card;
  final Color border;
  final Color divider;
  final Color text;
  final Color muted;
  final Color tint;
  final Color accentText;

  TextStyle get title =>
      TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: text);
  TextStyle get subtitle =>
      TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: muted);
}
