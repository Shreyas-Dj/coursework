import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';

import 'capture_screen.dart';
import '../services/app_preferences.dart';
import '../services/photogrammetry_api.dart';
import '../services/storage_service.dart';

class NewProjectScreen extends StatefulWidget {
  const NewProjectScreen({super.key});

  @override
  State<NewProjectScreen> createState() => _NewProjectScreenState();
}

class _NewProjectScreenState extends State<NewProjectScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _api = PhotogrammetryApi();
  List<String> _capturedPhotoPaths = [];
  bool _isSubmitting = false;
  String? _submissionError;

  static String _draftName = '';
  static String _draftObjectSize = 'Medium';
  static String _draftOutputFormat = 'OBJ';
  static String _draftMeshDensity = 'Medium';

  String get _objectSize => _draftObjectSize;
  String get _outputFormat => _draftOutputFormat;
  String get _meshDensity => _draftMeshDensity;

  @override
  void initState() {
    super.initState();
    _nameController.text = _draftName;
    _draftObjectSize = AppPreferences.defaultObjectSize;
    _draftOutputFormat = AppPreferences.defaultOutputFormat;
    _draftMeshDensity = AppPreferences.defaultMeshDensity;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  bool get _isFormValid {
    return _nameController.text.trim().isNotEmpty;
  }

  Future<void> _startCapture() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_isFormValid) return;

    final photoPaths = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(builder: (_) => const CaptureScreen()),
    );
    if (!mounted || photoPaths == null || photoPaths.isEmpty) return;
    setState(() {
      _capturedPhotoPaths = photoPaths;
      _submissionError = null;
    });
  }

  Future<void> _submitProject() async {
    if (!_formKey.currentState!.validate() ||
        _capturedPhotoPaths.isEmpty ||
        _isSubmitting) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submissionError = null;
    });
    try {
      await _api.createJob(
        projectName: _nameController.text.trim(),
        objectSize: _objectSize,
        outputFormat: _outputFormat,
        meshDensity: _meshDensity,
        photoPaths: _capturedPhotoPaths,
      );
      try {
        await StorageService.clearTemporaryPhotos(paths: _capturedPhotoPaths);
      } on FileSystemException catch (error) {
        debugPrint('Uploaded photos could not be removed from cache: $error');
      }
      if (mounted) Navigator.of(context).pop(true);
    } on DioException catch (error) {
      if (mounted) {
        final responseData = error.response?.data;
        final detail = responseData is Map<String, dynamic>
            ? responseData['detail']
            : null;
        setState(() {
          _submissionError = detail is String
              ? detail
              : error.message ??
                    'Could not connect to the reconstruction server.';
        });
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _submissionError = error.message);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  String? _validateProjectName(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Project name is required';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF101110),
      appBar: AppBar(
        backgroundColor: const Color(0xFF101110),
        foregroundColor: const Color(0xFFF0F0EE),
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
        ),
        title: const Text(
          'New Project',
          style: TextStyle(
            color: Color(0xFFF0F0EE),
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text(
                  'Configure a new scan',
                  style: TextStyle(
                    fontSize: 14,
                    color: const Color(0xFF888888),
                    letterSpacing: 0.12,
                  ),
                ),
                const SizedBox(height: 18),
                _fieldLabel('Project name'),
                TextFormField(
                  controller: _nameController,
                  onChanged: (value) {
                    _draftName = value;
                    setState(() {});
                  },
                  validator: _validateProjectName,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  style: const TextStyle(color: Color(0xFFF0F0EE)),
                  decoration: InputDecoration(
                    hintText: 'Red Mug, Trainers, Vase...',
                    hintStyle: const TextStyle(color: Color(0xFF666666)),
                    filled: true,
                    fillColor: const Color(0xFF191B18),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.zero,
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.zero,
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.zero,
                      borderSide: const BorderSide(
                        color: Color(0xFFC6F36A),
                        width: 1.2,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                _fieldLabel('Object size'),
                _segmentedChoiceRow(
                  values: const ['Small', 'Medium', 'Large'],
                  value: _objectSize,
                  selectedColor: const Color(0xFFC6F36A),
                  textColor: const Color(0xFFF0F0EE),
                  selectedTextColor: const Color(0xFF101110),
                  onChanged: (value) =>
                      setState(() => _draftObjectSize = value),
                ),
                const SizedBox(height: 22),
                _fieldLabel('Output format'),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF191B18),
                    borderRadius: BorderRadius.zero,
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _outputFormat,
                      dropdownColor: const Color(0xFF191B18),
                      icon: const Icon(Icons.arrow_drop_down_rounded),
                      style: const TextStyle(color: Color(0xFFC6EC7A)),
                      items: const [
                        DropdownMenuItem(value: 'OBJ', child: Text('OBJ')),
                        DropdownMenuItem(value: 'GLB', child: Text('GLB')),
                        DropdownMenuItem(value: 'STL', child: Text('STL')),
                        DropdownMenuItem(value: 'PLY', child: Text('PLY')),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _draftOutputFormat = value);
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                _fieldLabel('Mesh density'),
                _segmentedChoiceRow(
                  values: const ['Low', 'Medium', 'High'],
                  value: _meshDensity,
                  selectedColor: const Color(0xFFC6F36A),
                  textColor: const Color(0xFFF0F0EE),
                  selectedTextColor: const Color(0xFF101110),
                  onChanged: (value) =>
                      setState(() => _draftMeshDensity = value),
                ),
                const SizedBox(height: 24),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF191B18),
                    borderRadius: BorderRadius.zero,
                    border: Border.all(
                      color: const Color(0xFF343832),
                      width: 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: const [
                          Icon(
                            Icons.lightbulb_outline_rounded,
                            color: Color(0xFFC6F36A),
                            size: 18,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Tips',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFF0F0EE),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '• Keep the object evenly lit and avoid glare\n• Use a plain, contrasting background\n• Keep the camera level and rotate around the subject\n• Aim for 20+ overlapping shots before finishing',
                        style: TextStyle(color: Color(0xFFBDBDBD), height: 1.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: NewProjectActionBar(
        photoCount: _capturedPhotoPaths.length,
        isEnabled: _isFormValid,
        isSubmitting: _isSubmitting,
        errorMessage: _submissionError,
        onRetake: () => setState(() => _capturedPhotoPaths = []),
        onPrimaryAction: _capturedPhotoPaths.isEmpty
            ? _startCapture
            : _submitProject,
      ),
    );
  }

  Widget _segmentedChoiceRow({
    required List<String> values,
    required String value,
    required Color selectedColor,
    required Color textColor,
    required Color selectedTextColor,
    required ValueChanged<String> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF191B18),
        borderRadius: BorderRadius.zero,
        border: Border.all(color: const Color(0xFF343832), width: 1),
      ),
      child: Row(
        children: values.map((option) {
          final isSelected = option == value;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(option),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOut,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: isSelected ? selectedColor : Colors.transparent,
                  borderRadius: BorderRadius.zero,
                ),
                child: Text(
                  option,
                  style: TextStyle(
                    color: isSelected ? selectedTextColor : textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _fieldLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Color(0xFFB5B5B5),
        ),
      ),
    );
  }
}

class NewProjectActionBar extends StatelessWidget {
  const NewProjectActionBar({
    super.key,
    required this.photoCount,
    required this.isEnabled,
    required this.isSubmitting,
    required this.onRetake,
    required this.onPrimaryAction,
    this.errorMessage,
  });

  final int photoCount;
  final bool isEnabled;
  final bool isSubmitting;
  final String? errorMessage;
  final VoidCallback onRetake;
  final VoidCallback onPrimaryAction;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        decoration: const BoxDecoration(
          color: Color(0xFF101110),
          border: Border(top: BorderSide(color: Color(0xFF343832))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (photoCount > 0) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$photoCount photos ready to upload',
                      style: const TextStyle(
                        color: Color(0xFFBDBDBD),
                        fontSize: 13,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: isSubmitting ? null : onRetake,
                    child: const Text('Retake photos'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            if (errorMessage != null) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  errorMessage!,
                  style: const TextStyle(color: Color(0xFFFF7770)),
                ),
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: !isEnabled || isSubmitting ? null : onPrimaryAction,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFC6F36A),
                  foregroundColor: const Color(0xFF101110),
                  minimumSize: const Size.fromHeight(52),
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.zero,
                  ),
                ),
                child: isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        photoCount == 0
                            ? 'Start Capture'
                            : 'Submit $photoCount Photos',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
