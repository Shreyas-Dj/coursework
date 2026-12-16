import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_photgrammetry/models/job.dart';
import 'package:flutter_photgrammetry/screens/jobs_screen.dart';

void main() {
  testWidgets('jobs screen lists every job and opens the selected job', (
    tester,
  ) async {
    final jobs = [_job('job-1', 'First scan'), _job('job-2', 'Second scan')];
    Job? selectedJob;

    await tester.pumpWidget(
      MaterialApp(
        home: JobsScreen(
          jobs: jobs,
          isLoading: false,
          hasLoaded: true,
          onRefresh: () async {},
          onRetry: () {},
          onJobTapped: (job) => selectedJob = job,
        ),
      ),
    );

    expect(find.text('ALL JOBS'), findsOneWidget);
    expect(find.text('First scan'), findsOneWidget);
    expect(find.text('Second scan'), findsOneWidget);

    await tester.tap(find.text('Second scan'));
    expect(selectedJob, same(jobs[1]));
  });

  testWidgets('jobs screen displays an empty state when no jobs exist', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: JobsScreen(
          jobs: const [],
          isLoading: false,
          hasLoaded: true,
          onRefresh: () async {},
          onRetry: () {},
          onJobTapped: (_) {},
        ),
      ),
    );

    expect(find.text('No jobs created on this device yet.'), findsOneWidget);
  });
}

Job _job(String id, String name) => Job(
  jobId: id,
  projectName: name,
  outputFormat: 'glb',
  meshDensity: 'medium',
  status: 'queued',
  progress: 0,
  stage: 'Queued',
  fileCount: 6,
);
