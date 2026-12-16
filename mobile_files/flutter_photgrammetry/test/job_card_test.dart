import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_photgrammetry/models/job.dart';
import 'package:flutter_photgrammetry/widgets/job_card.dart';

void main() {
  testWidgets('job card shows only file type and photo count in its subtitle', (
    tester,
  ) async {
    const job = Job(
      jobId: 'job-1',
      projectName: 'Garden scan',
      objectSize: 'large',
      outputFormat: 'glb',
      meshDensity: 'high',
      status: 'queued',
      progress: 0,
      stage: 'Queued',
      fileCount: 12,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JobCard(job: job, onTap: () {}),
        ),
      ),
    );

    expect(find.text('GLB · 12 photos'), findsOneWidget);
    expect(find.textContaining('Large'), findsNothing);
    expect(find.textContaining('density'), findsNothing);
  });
}
