import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_photgrammetry/models/job.dart';
import 'package:flutter_photgrammetry/screens/home_screen.dart';
import 'package:flutter_photgrammetry/services/app_preferences.dart';
import 'package:flutter_photgrammetry/services/photogrammetry_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('home header stays pinned and jobs keep bottom padding', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    await AppPreferences.initialize();

    final jobs = List.generate(
      24,
      (index) => _job('job-$index', 'Project $index'),
    );
    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(api: _FakePhotogrammetryApi(jobs))),
    );
    await tester.pump();

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -5000));
    await tester.pumpAndSettle();

    expect(find.text('Photogrammetry'), findsOneWidget);
    expect(find.text('New project'), findsOneWidget);

    final lastCard = find.ancestor(
      of: find.text('Project 23'),
      matching: find.byType(GestureDetector),
    );
    final bottomNavigationBar = tester.getTopLeft(
      find.byType(BottomNavigationBar),
    );
    final bottomGap = bottomNavigationBar.dy - tester.getRect(lastCard).bottom;
    expect(bottomGap, greaterThanOrEqualTo(16));

    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _FakePhotogrammetryApi extends PhotogrammetryApi {
  _FakePhotogrammetryApi(this.jobs);

  final List<Job> jobs;

  @override
  Future<List<Job>> listJobs() async => jobs;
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
