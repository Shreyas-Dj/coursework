import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../services/app_preferences.dart';
import '../services/photogrammetry_api.dart';
import '../services/storage_service.dart';

const _background = Color(0xFF101110);
const _surface = Color(0xFF191B18);
const _border = Color(0xFF343832);
const _accent = Color(0xFFC6F36A);
const _text = Color(0xFFF1F3EC);
const _muted = Color(0xFF92978C);

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late String _objectSize;
  late String _outputFormat;
  late String _meshDensity;
  late int _photoCountReminder;
  late bool _photoCountReminderEnabled;
  late bool _showGridOverlay;
  int _temporaryPhotoBytes = 0;
  bool _isClearing = false;

  @override
  void initState() {
    super.initState();
    _objectSize = AppPreferences.defaultObjectSize;
    _outputFormat = AppPreferences.defaultOutputFormat;
    _meshDensity = AppPreferences.defaultMeshDensity;
    _photoCountReminder = AppPreferences.photoCountReminder;
    _photoCountReminderEnabled = AppPreferences.photoCountReminderEnabled;
    _showGridOverlay = AppPreferences.showGridOverlay;
    unawaited(_refreshStorage());
  }

  Future<void> _refreshStorage() async {
    final bytes = await StorageService.temporaryPhotoBytes();
    if (mounted) setState(() => _temporaryPhotoBytes = bytes);
  }

  Future<void> _clearTemporaryPhotos() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear temporary photos?'),
        content: const Text(
          'This removes captured photos currently waiting to be uploaded. '
          'Completed server jobs are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Clear photos'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isClearing = true);
    try {
      final clearedBytes = await StorageService.clearTemporaryPhotos();
      if (!mounted) return;
      setState(() => _temporaryPhotoBytes = 0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cleared ${_formatBytes(clearedBytes)} of photos.'),
        ),
      );
    } on FileSystemException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not clear temporary photos: ${error.message}'),
        ),
      );
      await _refreshStorage();
    } finally {
      if (mounted) setState(() => _isClearing = false);
    }
  }

  Future<void> _openServerSettings() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const ServerConnectionScreen()),
    );
  }

  void _showHelp() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Capture help'),
        content: const Text(
          'Keep the object evenly lit, avoid glare, and move around it in small '
          'steps. Keep the subject framed consistently and overlap neighboring '
          'photos. A plain background helps the reconstruction.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  void _showAbout() {
    showAboutDialog(
      context: context,
      applicationName: 'Photogrammetry',
      applicationVersion: '0.1.0',
      applicationLegalese: 'Photo-based 3D reconstruction client.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'APP CONFIGURATION',
                style: TextStyle(
                  color: _muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 12),
              _sectionCard(
                child: _NavigationRow(
                  icon: Icons.link,
                  title: 'Server connection',
                  subtitle: AppPreferences.serverBaseUrl,
                  onTap: _openServerSettings,
                ),
              ),
              const SizedBox(height: 24),
              _sectionTitle('Default scan options'),
              _sectionCard(
                child: Column(
                  children: [
                    _DropdownRow<String>(
                      label: 'Object size',
                      value: _objectSize,
                      options: const ['Small', 'Medium', 'Large'],
                      onChanged: (value) async {
                        setState(() => _objectSize = value);
                        await AppPreferences.setDefaultObjectSize(value);
                      },
                    ),
                    const Divider(height: 1, color: _border),
                    _DropdownRow<String>(
                      label: 'Output format',
                      value: _outputFormat,
                      options: const ['OBJ', 'GLB', 'PLY', 'STL'],
                      onChanged: (value) async {
                        setState(() => _outputFormat = value);
                        await AppPreferences.setDefaultOutputFormat(value);
                      },
                    ),
                    const Divider(height: 1, color: _border),
                    _DropdownRow<String>(
                      label: 'Mesh density',
                      value: _meshDensity,
                      options: const ['Low', 'Medium', 'High'],
                      onChanged: (value) async {
                        setState(() => _meshDensity = value);
                        await AppPreferences.setDefaultMeshDensity(value);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _sectionTitle('Capture preferences'),
              _sectionCard(
                child: Column(
                  children: [
                    _SwitchRow(
                      title: 'Photo-count reminder',
                      subtitle: 'Show the target while capturing',
                      value: _photoCountReminderEnabled,
                      onChanged: (value) async {
                        setState(() => _photoCountReminderEnabled = value);
                        await AppPreferences.setPhotoCountReminderEnabled(
                          value,
                        );
                      },
                    ),
                    const Divider(height: 1, color: _border, indent: 16),
                    _DropdownRow<int>(
                      label: 'Reminder target',
                      value: _photoCountReminder,
                      options: const [10, 20, 30, 40, 50],
                      suffix: 'photos',
                      onChanged: (value) async {
                        setState(() => _photoCountReminder = value);
                        await AppPreferences.setPhotoCountReminder(value);
                      },
                    ),
                    const Divider(height: 1, color: _border, indent: 16),
                    _SwitchRow(
                      title: 'Grid overlay',
                      subtitle: 'Show framing guides in the camera view',
                      value: _showGridOverlay,
                      onChanged: (value) async {
                        setState(() => _showGridOverlay = value);
                        await AppPreferences.setShowGridOverlay(value);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _sectionTitle('Storage'),
              _sectionCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Temporary photos'),
                          Text(
                            _formatBytes(_temporaryPhotoBytes),
                            style: const TextStyle(color: _accent),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.zero,
                        child: LinearProgressIndicator(
                          value: (_temporaryPhotoBytes / (512 * 1024 * 1024))
                              .clamp(0.0, 1.0),
                          minHeight: 8,
                          backgroundColor: _border,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            _accent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Bar scales to 512 MB; only app-tracked capture files are counted.',
                        style: TextStyle(color: _muted, fontSize: 11),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _isClearing ? null : _clearTemporaryPhotos,
                          icon: _isClearing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.delete_outline),
                          label: const Text('Clear temporary photos/cache'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _text,
                            side: const BorderSide(color: _border),
                            shape: const RoundedRectangleBorder(
                              borderRadius: BorderRadius.zero,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              _sectionTitle('Help & about'),
              _sectionCard(
                child: Column(
                  children: [
                    _NavigationRow(
                      icon: Icons.help_outline,
                      title: 'Capture guide',
                      subtitle: 'Tips for better 3D scans',
                      onTap: _showHelp,
                    ),
                    const Divider(height: 1, color: _border, indent: 56),
                    _NavigationRow(
                      icon: Icons.info_outline,
                      title: 'About Photogrammetry',
                      subtitle: 'Version 0.1.0',
                      onTap: _showAbout,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      title,
      style: const TextStyle(
        color: _text,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _sectionCard({required Widget child}) => Container(
    decoration: BoxDecoration(
      color: _surface,
      border: Border.all(color: _border),
    ),
    child: child,
  );

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class ServerConnectionScreen extends StatefulWidget {
  const ServerConnectionScreen({super.key});

  @override
  State<ServerConnectionScreen> createState() => _ServerConnectionScreenState();
}

class _ServerConnectionScreenState extends State<ServerConnectionScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  bool _isTesting = false;
  bool _isSaving = false;
  String? _connectionMessage;
  bool _connectionSucceeded = false;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: AppPreferences.serverBaseUrl);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  String? _validateUrl(String? value) {
    final text = value?.trim() ?? '';
    final uri = Uri.tryParse(text);
    if (uri == null ||
        !uri.hasScheme ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty) {
      return 'Enter a full http:// or https:// server URL';
    }
    return null;
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate() || _isTesting) return;
    setState(() {
      _isTesting = true;
      _connectionMessage = null;
    });
    try {
      await PhotogrammetryApi.testHealthAt(_urlController.text.trim());
      if (!mounted) return;
      setState(() {
        _connectionSucceeded = true;
        _connectionMessage = 'Server responded successfully.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connectionSucceeded = false;
        _connectionMessage = 'Could not reach the server: $error';
      });
    } finally {
      if (mounted) setState(() => _isTesting = false);
    }
  }

  Future<void> _saveConnection() async {
    if (!_formKey.currentState!.validate() || _isSaving) return;
    setState(() => _isSaving = true);
    final baseUrl = _urlController.text.trim().replaceFirst(RegExp(r'/+$'), '');
    await AppPreferences.setServerBaseUrl(baseUrl);
    PhotogrammetryApi.setBaseUrl(baseUrl);
    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(title: const Text('Server connection')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'API BASE URL',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _urlController,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  validator: _validateUrl,
                  style: const TextStyle(color: _text),
                  decoration: const InputDecoration(
                    hintText: 'http://192.168.1.20:8000',
                    hintStyle: TextStyle(color: _muted),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Use 10.0.2.2 for an Android emulator, 127.0.0.1 for an iOS simulator, or the server computer’s LAN address for a phone.',
                  style: TextStyle(color: _muted, fontSize: 12, height: 1.5),
                ),
                if (_connectionMessage != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _connectionMessage!,
                    style: TextStyle(
                      color: _connectionSucceeded
                          ? _accent
                          : const Color(0xFFFF7770),
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: _isTesting ? null : _testConnection,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _text,
                      side: const BorderSide(color: _border),
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                    child: _isTesting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Test connection'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isSaving ? null : _saveConnection,
                    child: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _background,
                            ),
                          )
                        : const Text('Save connection'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavigationRow extends StatelessWidget {
  const _NavigationRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(icon, color: _accent, size: 20),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: _text, fontSize: 13)),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: _muted, size: 18),
        ],
      ),
    ),
  );
}

class _DropdownRow<T> extends StatelessWidget {
  const _DropdownRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.suffix = '',
  });

  final String label;
  final T value;
  final List<T> options;
  final ValueChanged<T> onChanged;
  final String suffix;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: _text)),
        ),
        DropdownButton<T>(
          value: value,
          dropdownColor: _surface,
          underline: const SizedBox.shrink(),
          style: const TextStyle(color: _accent, fontSize: 12),
          items: options
              .map(
                (option) => DropdownMenuItem<T>(
                  value: option,
                  child: Text('$option${suffix.isEmpty ? '' : ' $suffix'}'),
                ),
              )
              .toList(),
          onChanged: (nextValue) {
            if (nextValue != null) onChanged(nextValue);
          },
        ),
      ],
    ),
  );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: _text)),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(color: _muted, fontSize: 11),
              ),
            ],
          ),
        ),
        Switch(value: value, onChanged: onChanged),
      ],
    ),
  );
}
