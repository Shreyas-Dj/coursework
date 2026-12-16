import 'package:flutter/material.dart';

import '../models/job.dart';
import '../widgets/job_card.dart';

const _surfaceColor = Color(0xFF191B18);
const _borderColor = Color(0xFF343832);
const _accentColor = Color(0xFFC6F36A);
const _mutedColor = Color(0xFF888888);

class JobsScreen extends StatelessWidget {
  const JobsScreen({
    super.key,
    required this.jobs,
    required this.isLoading,
    required this.hasLoaded,
    required this.onRefresh,
    required this.onRetry,
    required this.onJobTapped,
    this.loadError,
  });

  final List<Job> jobs;
  final bool isLoading;
  final bool hasLoaded;
  final String? loadError;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;
  final ValueChanged<Job> onJobTapped;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: onRefresh,
        color: _accentColor,
        backgroundColor: _surfaceColor,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 18),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'ALL JOBS',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFF1F3EC),
                        letterSpacing: 1,
                      ),
                    ),
                    Text(
                      '${jobs.length} ${jobs.length == 1 ? 'JOB' : 'JOBS'}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: _mutedColor,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (loadError != null && hasLoaded)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Text(
                    'Could not refresh jobs: $loadError',
                    style: const TextStyle(color: Color(0xFFFF7770)),
                  ),
                ),
              ),
            if (isLoading && !hasLoaded)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(top: 48),
                  child: Center(
                    child: CircularProgressIndicator(color: _accentColor),
                  ),
                ),
              )
            else if (loadError != null && !hasLoaded)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 32, 20, 0),
                  child: Column(
                    children: [
                      Text(
                        loadError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFFFF7770)),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: onRetry,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              )
            else if (jobs.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: _surfaceColor,
                      border: Border.all(color: _borderColor, width: 0.5),
                    ),
                    child: const Column(
                      children: [
                        Icon(
                          Icons.list_alt_rounded,
                          color: Color(0xFF555555),
                          size: 32,
                        ),
                        SizedBox(height: 10),
                        Text(
                          'No jobs created on this device yet.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: _mutedColor),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverToBoxAdapter(
                  child: ClipRRect(
                    borderRadius: BorderRadius.zero,
                    child: Container(
                      color: _surfaceColor,
                      child: Column(
                        children: [
                          for (var index = 0; index < jobs.length; index++) ...[
                            JobCard(
                              job: jobs[index],
                              onTap: () => onJobTapped(jobs[index]),
                            ),
                            if (index < jobs.length - 1)
                              const Divider(
                                height: 1,
                                thickness: 0.5,
                                color: _borderColor,
                                indent: 74,
                              ),
                          ],
                        ],
                      ),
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
