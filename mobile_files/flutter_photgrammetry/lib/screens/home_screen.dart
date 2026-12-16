// This is the first screen people see. It shows a button to start a scan
// and a list of recent 3D reconstruction jobs.

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'new_project_screen.dart';
import 'settings_screen.dart';
import 'jobs_screen.dart';
import '../models/job.dart';
import '../services/photogrammetry_api.dart';
import '../widgets/job_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.api});

  final PhotogrammetryApi? api;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final PhotogrammetryApi _api;
  Timer? _pollTimer;

  // True while the job list is being loaded.
  bool _isLoading = false;
  bool _requestInFlight = false;
  bool _hasLoaded = false;
  String? _loadError;

  // The jobs shown on this screen.
  List<Job> _jobs = [];

  // The selected bottom menu item. Home is item 0.
  int _selectedNavIndex = 0;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? PhotogrammetryApi();
    // Load the job list when the home screen first opens.
    _loadJobs();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) => _loadJobs());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  // Loads jobs and refreshes the screen when they are ready.
  Future<void> _loadJobs() async {
    if (_requestInFlight) return;
    _requestInFlight = true;
    if (!_hasLoaded && mounted) setState(() => _isLoading = true);

    try {
      final jobs = await _api.listJobs();
      if (!mounted) return;
      setState(() {
        _jobs = jobs;
        _loadError = null;
        _hasLoaded = true;
      });
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() => _loadError = _apiErrorMessage(error));
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error.message);
    } finally {
      _requestInFlight = false;
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _onJobTapped(Job job) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(job.projectName),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Status: ${job.status}'),
            Text('Stage: ${job.stage} (${job.progress}%)'),
            if (job.error != null && job.error!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                job.error!,
                style: const TextStyle(color: Color(0xFFFF7770)),
              ),
            ],
            if (job.status == 'completed') ...[
              const SizedBox(height: 12),
              SelectableText(
                '${_api.baseUrl}/jobs/${job.jobId}/result',
                style: const TextStyle(color: Color(0xFFC6F36A)),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _onNewJobTapped() async {
    final submitted = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const NewProjectScreen()));
    if (submitted == true) await _loadJobs();
  }

  String _apiErrorMessage(DioException error) {
    final responseData = error.response?.data;
    final detail = responseData is Map<String, dynamic>
        ? responseData['detail']
        : null;
    return detail is String
        ? detail
        : error.message ?? 'Could not connect to the reconstruction server.';
  }

  Future<void> _onNavigationTapped(int index) async {
    if (index == 2) {
      _onNewJobTapped();
    } else if (index == 3) {
      setState(() => _selectedNavIndex = index);
      await Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => const SettingsScreen()));
      if (!mounted) return;
      setState(() => _selectedNavIndex = 0);
      await _loadJobs();
    } else {
      setState(() => _selectedNavIndex = index);
    }
  }

  Widget _buildHomeHeader() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: const Text(
              'Photogrammetry',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w500,
                color: Color(0xFFF1F3EC),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: GestureDetector(
            onTap: _onNewJobTapped,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: const BoxDecoration(
                color: Color(0xFFC6F36A),
                borderRadius: BorderRadius.zero,
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: Color(0xFF101110),
                      borderRadius: BorderRadius.zero,
                    ),
                    child: const Icon(
                      Icons.add,
                      color: Color(0xFFF1F3EC),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'New project',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF111111),
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    color: Color(0xFF555555),
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF101110),

      // Keep the page safe from the phone's system bars and let it scroll.
      body: _selectedNavIndex == 1
          ? JobsScreen(
              jobs: _jobs,
              isLoading: _isLoading,
              hasLoaded: _hasLoaded,
              loadError: _loadError,
              onRefresh: _loadJobs,
              onRetry: _loadJobs,
              onJobTapped: _onJobTapped,
            )
          : SafeArea(
              child: Column(
                children: [
                  _buildHomeHeader(),
                  Expanded(
                    child: RefreshIndicator(
                      // Pull down to load the jobs again.
                      onRefresh: _loadJobs,
                      color: const Color(0xFFC6F36A),
                      backgroundColor: const Color(0xFF191B18),
                      child: CustomScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),

                        slivers: [
                          // Title above the recent jobs list.
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'RECENT JOBS',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: Color(0xFF888888),
                                      letterSpacing: 0.05,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        setState(() => _selectedNavIndex = 1),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF888888),
                                      padding: EdgeInsets.zero,
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    child: const Text(
                                      'View all',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Color(0xFF888888),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // Show a spinner, an empty message, or the available jobs.
                          if (_loadError != null && _hasLoaded)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                ),
                                child: Text(
                                  'Could not refresh jobs: $_loadError',
                                  style: const TextStyle(
                                    color: Color(0xFFFF7770),
                                  ),
                                ),
                              ),
                            ),
                          if (_isLoading && !_hasLoaded)
                            // The jobs are still loading.
                            const SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.only(top: 48),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    color: Color(0xFFC6F36A),
                                  ),
                                ),
                              ),
                            )
                          else if (_loadError != null && !_hasLoaded)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  32,
                                  20,
                                  0,
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      _loadError!,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Color(0xFFFF7770),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    TextButton(
                                      onPressed: _loadJobs,
                                      child: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if (_jobs.isEmpty)
                            // There are no jobs to show yet.
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  12,
                                  20,
                                  0,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.all(32),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF191B18),
                                    borderRadius: BorderRadius.zero,
                                    border: Border.all(
                                      color: const Color(0xFF343832),
                                      width: 0.5,
                                    ),
                                  ),
                                  child: const Column(
                                    children: [
                                      Icon(
                                        Icons.view_in_ar_rounded,
                                        color: Color(0xFF333333),
                                        size: 32,
                                      ),
                                      SizedBox(height: 10),
                                      Text(
                                        'No jobs yet. Tap "New project" to get started.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: Color(0xFF555555),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          else
                            // Put the job cards together in one rounded container.
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              sliver: SliverToBoxAdapter(
                                child: ClipRRect(
                                  // Round the outside corners of the whole job list.
                                  borderRadius: BorderRadius.zero,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF191B18),
                                      borderRadius: BorderRadius.zero,
                                    ),
                                    child: Column(
                                      children: [
                                        for (
                                          int i = 0;
                                          i < _jobs.length;
                                          i++
                                        ) ...[
                                          JobCard(
                                            job: _jobs[i],
                                            onTap: () => _onJobTapped(_jobs[i]),
                                          ),
                                          // Separate each job from the next one.
                                          if (i < _jobs.length - 1)
                                            const Divider(
                                              height: 1,
                                              thickness: 0.5,
                                              color: Color(0xFF343832),
                                              indent: 74, // Line up the divider with the job text.
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          const SliverToBoxAdapter(child: SizedBox(height: 24)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

      // Menu at the bottom for moving between app sections.
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedNavIndex,
        onTap: _onNavigationTapped,
        backgroundColor: const Color(0xFF191B18),
        selectedItemColor: const Color(0xFFC6F36A),
        unselectedItemColor: const Color(0xFF92978C),
        type: BottomNavigationBarType.fixed,
        selectedFontSize: 10,
        unselectedFontSize: 10,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.list_outlined),
            activeIcon: Icon(Icons.list_rounded),
            label: 'Jobs',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.camera_alt_outlined),
            activeIcon: Icon(Icons.camera_alt_rounded),
            label: 'Capture',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.settings_outlined),
            activeIcon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
